{-# OPTIONS_GHC -Wno-incomplete-uni-patterns #-}
-- | The read-only Mercury sandbox adapter, against documented-shape fixtures
-- and a mock HTTP server on loopback. No test talks to Mercury.
module MercurySpec (spec) where

import Continuity.Mercury.Client
import Continuity.Mercury.Import qualified as I
import Continuity.Mercury.Types
import Continuity.Model
import Continuity.Money
import Continuity.Simulation.Scenario (runStep)
import Data.Aeson (Value, eitherDecode, eitherDecodeFileStrict)
import Data.Aeson.Types (parseEither)
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Lazy.Char8 qualified as BLC
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8)
import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist
import Network.HTTP.Types
import Network.Wai qualified as W
import Network.Wai.Handler.Warp (testWithApplication)
import Test.Hspec
import TestDb

fixture :: FilePath -> IO BL.ByteString
fixture f = BL.readFile ("test/fixtures/sandbox/" <> f)

decodeFixture :: (Value -> Either String a) -> FilePath -> IO a
decodeFixture p f = either error pure . (>>= p) =<< eitherDecodeFileStrict ("test/fixtures/sandbox/" <> f)

accountsF :: IO [MAccount]
accountsF = pageItems <$> decodeFixture (parseEither (parsePaged "accounts")) "accounts.json"

txnsF :: IO [MTransaction]
txnsF = do
  a <- decodeFixture (parseEither (parsePaged "transactions")) "transactions-page1.json"
  b <- decodeFixture (parseEither (parsePaged "transactions")) "transactions-page2.json"
  pure (pageItems a <> pageItems b)

-- | Decode one transaction after editing its JSON text.
decodeTxnWith :: (BL.ByteString -> BL.ByteString) -> IO (Either String MTransaction)
decodeTxnWith edit = do
  body <- fixture "transactions-page1.json"
  pure $ do
    v <- eitherDecode (edit body)
    page <- parseEither (parsePaged "transactions") v
    case pageItems page of
      (t : _) -> pure t
      [] -> Left "empty page"

edit :: String -> String -> BL.ByteString -> BL.ByteString
edit old new = BLC.pack . T.unpack . T.replace (T.pack old) (T.pack new) . T.pack . BLC.unpack

-- Mock server -------------------------------------------------------------------

data Seen = Seen {seenMethod :: Method, seenPath :: Text, seenQuery :: Query, seenAuth :: Maybe Text}

-- | Serve responses from @respond@, recording every request.
withMock :: (IORef Int -> W.Request -> IO W.Response) -> (SandboxConfig -> IORef [Seen] -> IO a) -> IO a
withMock respond action = do
  seen <- newIORef []
  calls <- newIORef 0
  let app req k = do
        modifyIORef seen (<> [Seen (W.requestMethod req) (decodeUtf8 (W.rawPathInfo req)) (W.queryString req) (decodeUtf8 <$> lookup hAuthorization (W.requestHeaders req))])
        modifyIORef calls (+ 1)
        respond calls req >>= k
  testWithApplication (pure app) $ \port -> do
    let Right tok = mkToken "secret-token:mercury_sandbox_fixture"
        Right cfg = mkConfig tok (Just ("http://127.0.0.1:" <> T.pack (show port) <> "/api/v1"))
    action cfg {scBaseDelayMicros = 1000, scMaxRetries = 2} seen

json :: Status -> BL.ByteString -> IO W.Response
json s = pure . W.responseLBS s [(hContentType, "application/json")]

-- | Fixture pages for the documented endpoints, chained by cursor.
documented :: IORef Int -> W.Request -> IO W.Response
documented _ req = case (W.rawPathInfo req, lookup "start_after" (W.queryString req)) of
  ("/api/v1/accounts", _) -> json status200 =<< fixture "accounts.json"
  ("/api/v1/transactions", Nothing) -> json status200 =<< fixture "transactions-page1.json"
  ("/api/v1/transactions", Just (Just "00000000-0000-4000-8000-000000000003")) -> json status200 =<< fixture "transactions-page2.json"
  _ -> json status404 "{}"

spec :: Spec
spec = do
  describe "decoding (documented response shapes)" $ do
    it "decodes accounts, keeping only the last four account digits" $ do
      (a : _) <- accountsF
      maLast4 a `shouldBe` "0001"
      maCurrent a `shouldBe` Cents 12_545_025
      maAvailable a `shouldBe` Cents 12_045_025
    it "decodes transactions with exact cents and signed amounts" $ do
      ts <- txnsF
      map mtAmount (take 3 ts) `shouldBe` [Cents 5_000_000, Cents (-1_240_000), Cents (-980_050)]
    it "rejects a sub-cent amount instead of rounding it" $
      decodeTxnWith (edit "50000.0," "50000.005,") >>= (`shouldSatisfy` isLeft)
    it "rejects a status Mercury does not document" $
      decodeTxnWith (edit "\"status\": \"sent\"" "\"status\": \"settled\"") >>= (`shouldSatisfy` isLeft)
    it "rejects a transaction missing a required field" $
      decodeTxnWith (edit "\"createdAt\"" "\"createdAtX\"") >>= (`shouldSatisfy` isLeft)

  describe "mapping into the domain model" $ do
    it "imports only active Mercury deposit accounts and explains what it skipped" $ do
      p <- I.plan <$> accountsF <*> txnsF
      map fst (I.planAccounts p) `shouldBe` ["6c1f6a8e-0d1b-4c7e-9a40-1d2a3b4c5d01"]
      map I.issueDetail (I.planSkipped p)
        `shouldMatchList` [ "account is archived"
                          , "account type 'external' is not a Mercury deposit account"
                          , "belongs to an account that was not imported"
                          ]
    it "derives rails from kind and routing details, like event ingestion" $ do
      p <- I.plan <$> accountsF <*> txnsF
      I.planRails p `shouldBe` Map.fromList [("ach", 2), ("card", 1), ("domestic_wire", 2), ("wire_drawdown", 1)]
    it "back-derives the opening balance and compares available balances honestly" $ do
      p <- I.plan <$> accountsF <*> txnsF
      let [r] = I.planReconciliation p
      I.rcDerivedOpening r `shouldBe` Cents 8_788_537 -- 125,450.25 − (50,000 − 12,400 − 35.12)
      I.rcContinuityAvailable r `shouldBe` Cents 10_584_925 -- current − two pending 9,800.50 debits
      I.rcMercuryAvailable r `shouldBe` Cents 12_045_025 -- differs; reported, not hidden
    it "labels every imported transaction as sandbox data" $ do
      p <- I.plan <$> accountsF <*> txnsF
      map (txnSource . snd) (I.planTxns p) `shouldSatisfy` all (== "mercury_sandbox")
      [txnPartnerBank | (_, a) <- I.planAccounts p, let txnPartnerBank = accountPartnerBankId a] `shouldBe` [PartnerBankKey "unattributed"]

  describe "HTTP client (mock server)" $ do
    it "follows cursors, authenticates, and only ever sends GET" $
      withMock documented $ \cfg seen -> do
        m <- newManager
        Right as <- listAccounts m cfg
        Right ts <- listTransactions m cfg
        (length as, length ts) `shouldBe` (3, 7)
        reqs <- readIORef seen
        map seenMethod reqs `shouldSatisfy` all (== "GET")
        map seenAuth reqs `shouldSatisfy` all (== Just "Bearer secret-token:mercury_sandbox_fixture")
        map (lookup "start_after" . seenQuery) (filter ((== "/api/v1/transactions") . seenPath) reqs)
          `shouldBe` [Nothing, Just (Just "00000000-0000-4000-8000-000000000003")]
        map (lookup "limit" . seenQuery) reqs `shouldSatisfy` all (== Just (Just "500"))
    it "does not retry a rejected token" $
      withMock (\_ _ -> json status401 "{\"errors\":{\"message\":\"Unauthorized\"}}") $ \cfg seen -> do
        m <- newManager
        listAccounts m cfg `shouldReturn` Left Unauthorized
        length <$> readIORef seen `shouldReturn` 1
    it "retries rate limiting and recovers" $
      withMock
        ( \calls req -> do
            n <- readIORef calls
            if n == 1 then pure (W.responseLBS status429 [("Retry-After", "0")] "") else documented calls req
        )
        $ \cfg seen -> do
          m <- newManager
          fmap length <$> listAccounts m cfg `shouldReturn` Right 3
          length <$> readIORef seen `shouldReturn` 2
    it "gives up on persistent server errors after bounded retries" $
      withMock (\_ _ -> json status503 "{}") $ \cfg seen -> do
        m <- newManager
        listAccounts m cfg `shouldReturn` Left (ServerError 503)
        length <$> readIORef seen `shouldReturn` 3 -- first attempt + 2 retries
    it "reports a body that does not match the documented schema" $
      withMock (\_ _ -> json status200 "{\"accounts\":[{\"id\":\"x\"}],\"page\":{}}") $ \cfg _ -> do
        m <- newManager
        r <- listAccounts m cfg
        r `shouldSatisfy` \case Left (BadResponse _) -> True; _ -> False
    it "refuses to loop on a repeated cursor" $
      -- every request gets page 1 again, so its next cursor repeats
      withMock (\_ _ -> fixture "transactions-page1.json" >>= json status200) $ \cfg _ -> do
        m <- newManager
        r <- listTransactions m cfg
        r `shouldSatisfy` \case Left (PaginationError _) -> True; _ -> False

  describe "safety" $ do
    let Right tok = mkToken "secret-token:x"
    it "refuses Mercury's production API" $
      fmap scBaseUrl (mkConfig tok (Just "https://api.mercury.com/api/v1")) `shouldSatisfy` isLeft
    it "refuses arbitrary hosts" $
      fmap scBaseUrl (mkConfig tok (Just "https://example.com/api/v1")) `shouldSatisfy` isLeft
    it "defaults to the sandbox" $
      fmap scBaseUrl (mkConfig tok Nothing) `shouldBe` Right "https://api-sandbox.mercury.com/api/v1"
    it "never prints the token" $
      show tok `shouldBe` "<redacted>"

  around withDb $ describe "import into PostgreSQL" $ do
    it "writes a labelled read-only organization, replaces it on re-import, and never ties it to an incident" $ \pool -> do
      p <- I.plan <$> accountsF <*> txnsF
      (n1, n2, sources, viewer, impacts, cases) <- runDb pool $ do
        n1 <- I.apply at "fixtures" p
        n2 <- I.apply at "fixtures" p -- idempotent replace
        runStep "outage" -- a Choice incident must not claim unattributed accounts
        ts <- selectList [TxnOrgId ==. OrganizationKey I.importOrgId] []
        v <- get (AppUserKey I.importUserId)
        imps <- count [IncidentImpactOrgId ==. OrganizationKey I.importOrgId]
        cs <- selectList [DuplicateCaseOrgId ==. OrganizationKey I.importOrgId] []
        pure (n1, n2, map (txnSource . entityVal) ts, fmap appUserRole v, imps, map (duplicateCaseConfidence . entityVal) cs)
      (n1, n2, length sources) `shouldBe` (6, 6, 6)
      sources `shouldSatisfy` all (== "mercury_sandbox")
      viewer `shouldBe` Just "admin"
      impacts `shouldBe` 0
      -- the same wire-then-ACH pattern is detected on imported data
      cases `shouldBe` ["high"]
  where
    at = UTCTime (fromGregorian 2026 12 20) 0
    isLeft = either (const True) (const False)
