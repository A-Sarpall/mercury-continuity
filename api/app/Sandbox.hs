-- | @continuity-sandbox@: read-only import from the Mercury sandbox.
--
-- > continuity-sandbox check    # fetch, validate and print the mapping report; writes nothing
-- > continuity-sandbox import   # the same, then write it into the LOCAL database
--
-- The token is read from MERCURY_SANDBOX_TOKEN and used only in this process.
-- The web API never reads it, so a hosted demo cannot expose it. Imports are
-- refused when CONTINUITY_PUBLIC_DEMO is set or DATABASE_URL is not local.
module Main (main) where

import Continuity.Mercury.Client
import Continuity.Mercury.Import qualified as I
import Continuity.Mercury.Types
import Continuity.Money (formatUsd)
import Control.Monad (forM_, unless, when)
import Control.Monad.Logger (runNoLoggingT)
import Data.ByteString.Char8 qualified as BC
import Data.List (isInfixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Time (getCurrentTime)
import Database.Persist.Postgresql (createPostgresqlPool, runSqlPool)
import System.Environment (getArgs, lookupEnv)
import System.Exit (exitFailure)
import System.IO (stderr)

main :: IO ()
main = do
  args <- getArgs
  case args of
    ["check"] -> run False
    ["import"] -> run True
    _ -> usage

usage :: IO ()
usage = do
  putStrLn "usage: continuity-sandbox (check | import)"
  putStrLn "  check   fetch accounts and transactions from the Mercury sandbox, validate them,"
  putStrLn "          and print how they map into Continuity. Writes nothing."
  putStrLn "  import  the same, then replace the 'Mercury sandbox' organization in the local database."
  putStrLn ""
  putStrLn "Requires MERCURY_SANDBOX_TOKEN (a sandbox token; see docs/SANDBOX.md)."
  exitFailure

die' :: Text -> IO a
die' msg = TIO.hPutStrLn stderr ("error: " <> msg) >> exitFailure

run :: Bool -> IO ()
run write = do
  public <- lookupEnv "CONTINUITY_PUBLIC_DEMO"
  when (isJust public) (die' "Refusing to run: CONTINUITY_PUBLIC_DEMO is set. The sandbox import is for local review only.")
  dbUrl <- fromMaybe "postgresql://continuity@localhost:54329/continuity" <$> lookupEnv "DATABASE_URL"
  when (write && not (any (`isInfixOf` dbUrl) ["@localhost", "@127.0.0.1", "host=localhost", "host=127.0.0.1"])) $
    die' "Refusing to import into a non-local database. Imported sandbox data stays on your machine."
  raw <- lookupEnv "MERCURY_SANDBOX_TOKEN"
  token <- case raw of
    Nothing -> die' "MERCURY_SANDBOX_TOKEN is not set. See docs/SANDBOX.md for how to create a sandbox token."
    Just r -> either (die' . describeError) pure (mkToken (T.pack r))
  override <- fmap T.pack <$> lookupEnv "MERCURY_SANDBOX_BASE_URL"
  cfg <- either (die' . describeError) pure (mkConfig token override)
  m <- newManager
  TIO.putStrLn ("Reading (GET only) from " <> scBaseUrl cfg)
  accounts <- either (die' . describeError) pure =<< listAccounts m cfg
  txns <- either (die' . describeError) pure =<< listTransactions m cfg
  let p = I.plan accounts txns
  report accounts txns p
  when write $ do
    pool <- runNoLoggingT (createPostgresqlPool (BC.pack dbUrl) 2)
    now <- getCurrentTime
    n <- runSqlPool (I.apply now (scBaseUrl cfg) p) pool
    TIO.putStrLn ("\nImported " <> tshow n <> " transactions as organization '" <> I.importOrgId <> "'.")
    TIO.putStrLn "Open the app and choose the persona 'Sandbox Viewer' to browse it. Simulation reset removes it; re-run to restore."

report :: [MAccount] -> [MTransaction] -> I.Plan -> IO ()
report accounts txns p = do
  TIO.putStrLn ("\nFetched " <> tshow (length accounts) <> " accounts and " <> tshow (length txns) <> " transactions; all passed schema validation.")
  TIO.putStrLn ("Organization: " <> I.planOrgName p)
  TIO.putStrLn "\nBalances (Continuity derives balances from transactions; the opening balance is back-derived):"
  forM_ (I.planReconciliation p) $ \r ->
    TIO.putStrLn $
      "  " <> I.rcAccount r <> ": Mercury current " <> formatUsd (I.rcMercuryCurrent r)
        <> ", available " <> formatUsd (I.rcMercuryAvailable r)
        <> " | Continuity available " <> formatUsd (I.rcContinuityAvailable r)
        <> (if I.rcContinuityAvailable r == I.rcMercuryAvailable r then " (matches)" else " (differs: Mercury applies holds Continuity can't see)")
  TIO.putStrLn "\nRails derived from kind + routing details:"
  forM_ (Map.toList (I.planRails p)) $ \(r, n) -> TIO.putStrLn ("  " <> r <> ": " <> tshow n)
  unless (null (I.planSkipped p)) $ do
    TIO.putStrLn "\nSkipped:"
    forM_ (I.planSkipped p) $ \i -> TIO.putStrLn ("  " <> I.issueSubject i <> ": " <> I.issueDetail i)
  TIO.putStrLn "\nLimitations:"
  forM_ (I.planNotes p) $ \i -> TIO.putStrLn ("  " <> I.issueSubject i <> ": " <> I.issueDetail i)

tshow :: Show a => a -> Text
tshow = T.pack . show
