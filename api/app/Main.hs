module Main (main) where

import Continuity.Api (Env (..), PublicDemo (..), app)
import Continuity.Model (SimulationState, migrateAll)
import Continuity.RateLimit (newLimiter)
import Continuity.Simulation.Seed (resetDatabase)
import Continuity.World (WorldConfig (..), defaultWorldConfig, ensureRegistry, worldCount)
import Control.Monad (unless, when)
import Control.Monad.Logger (runNoLoggingT)
import Data.ByteString.Char8 qualified as BC
import Data.Maybe (fromMaybe, isJust)
import Database.Persist (count)
import Database.Persist.Postgresql (createPostgresqlPool, runMigrationQuiet, runSqlPool)
import Database.Persist.Sql (Filter)
import Network.Wai.Handler.Warp (run)
import System.Environment (lookupEnv)
import System.Exit (die)
import System.IO (BufferMode (..), hSetBuffering, stdout)
import Text.Read (readMaybe)

main :: IO ()
main = do
  hSetBuffering stdout LineBuffering
  publicDemo <- isJust <$> lookupEnv "CONTINUITY_PUBLIC_DEMO"
  dbUrl <- lookupEnv "DATABASE_URL"
  port <- maybe 8000 read <$> lookupEnv "PORT"
  poolSize <- fromMaybe 8 . (>>= readMaybe) <$> lookupEnv "CONTINUITY_DB_POOL"
  if publicDemo then servePublic dbUrl port poolSize else serveLocal dbUrl port poolSize

-- | One shared synthetic world in the @public@ schema (development, presenting).
serveLocal :: Maybe String -> Int -> Int -> IO ()
serveLocal dbUrl port poolSize = do
  let url = fromMaybe "postgresql://continuity@localhost:54329/continuity" dbUrl
  pool <- runNoLoggingT (createPostgresqlPool (BC.pack url) poolSize)
  -- Seed the synthetic world on first boot (or after a schema reset).
  seeded <- runSqlPool (runMigrationQuiet migrateAll >> count ([] :: [Filter SimulationState])) pool
  when (seeded == 0) (runSqlPool resetDatabase pool)
  putStrLn ("Continuity API (local simulation mode) on http://localhost:" <> show port)
  run port (app (Env pool Nothing))

-- | The hosted demo: a private world per visitor, rate limits, CORS for the
-- configured frontend only, no webhook route. Refuses to start half-configured.
servePublic :: Maybe String -> Int -> Int -> IO ()
servePublic dbUrl port poolSize = do
  url <- maybe (die "CONTINUITY_PUBLIC_DEMO requires DATABASE_URL.") pure dbUrl
  origins <- maybe [] (filter (not . BC.null) . map BC.strip . BC.split ',' . BC.pack) <$> lookupEnv "CONTINUITY_ALLOWED_ORIGINS"
  when (null origins) (die "CONTINUITY_PUBLIC_DEMO requires CONTINUITY_ALLOWED_ORIGINS (the frontend's origin, e.g. https://example.vercel.app).")
  let allowed o = any (`BC.isPrefixOf` o) ["https://", "http://localhost:", "http://127.0.0.1:"]
  unless (all allowed origins) (die "CONTINUITY_ALLOWED_ORIGINS must be https:// origins (or http://localhost:<port> for a local check).")
  token <- lookupEnv "MERCURY_SANDBOX_TOKEN"
  when (isJust token) (die "Refusing to start: MERCURY_SANDBOX_TOKEN must never be set on the public demo.")
  maxWorlds <- fromMaybe (wcMaxWorlds defaultWorldConfig) . (>>= readMaybe) <$> lookupEnv "CONTINUITY_MAX_WORLDS"
  idle <- fromMaybe (wcIdleMinutes defaultWorldConfig) . (>>= readMaybe) <$> lookupEnv "CONTINUITY_WORLD_IDLE_MINUTES"
  pool <- runNoLoggingT (createPostgresqlPool (BC.pack url) poolSize)
  live <- runSqlPool (ensureRegistry >> worldCount) pool
  limiter <- newLimiter
  putStrLn ("Continuity API (public demo) on port " <> show port <> ": " <> show live <> " live worlds, cap " <> show maxWorlds <> ", idle TTL " <> show idle <> " min")
  run port (app (Env pool (Just (PublicDemo (WorldConfig maxWorlds idle) limiter origins))))
