{-# OPTIONS_GHC -Wno-incomplete-uni-patterns -Wno-x-partial #-}
-- | Public-demo isolation: private worlds, eviction, and the HTTP contract.
module WorldSpec (spec) where

import Continuity.Api (Env (..), PublicDemo (..), app)
import Continuity.App (DB)
import Continuity.Model
import Continuity.RateLimit (newLimiter)
import Continuity.Simulation.Scenario (runStep)
import Continuity.World
import Control.Monad (forM_, void)
import Data.Aeson (Value (..), decode)
import Data.Aeson.KeyMap qualified as KM
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Database.Persist
import Database.Persist.Sql (Single (..), rawExecute, rawSql)
import Network.HTTP.Client qualified as H
import Network.HTTP.Types (statusCode)
import Network.Wai.Handler.Warp (testWithApplication)
import Test.Hspec
import TestDb

-- | Drop every world left by earlier tests.
clean :: DB ()
clean = do
  ensureRegistry
  ws <- rawSql "SELECT nspname::text FROM pg_namespace WHERE nspname LIKE 'w\\_%'" []
  forM_ ws $ \(Single s) -> rawExecute ("DROP SCHEMA " <> s <> " CASCADE") []
  rawExecute "DELETE FROM public.demo_world" []

inWorld :: WorldId -> DB a -> DB a
inWorld w act = do
  ok <- enterWorld w
  if ok then act else error "world missing"

schemas :: DB [Text]
schemas = map (\(Single s) -> s) <$> rawSql "SELECT nspname::text FROM pg_namespace WHERE nspname LIKE 'w\\_%' ORDER BY 1" []

cfg :: WorldConfig
cfg = WorldConfig {wcMaxWorlds = 3, wcIdleMinutes = 120}

spec :: Spec
spec = around (\k -> withDb (\pool -> runDb pool clean >> k pool)) $ do
  it "accepts only server-shaped world ids" $ \_ -> do
    parseWorldId "0123456789abcdef0123456789abcdef" `shouldSatisfy` isJust
    mapM_
      (\t -> parseWorldId t `shouldBe` Nothing)
      ["", "public", "0123456789ABCDEF0123456789ABCDEF", "0123456789abcdef0123456789abcde; DROP SCHEMA public", "w_0123456789abcdef0123456789abcdef"]

  it "gives each visitor a private, fully seeded world" $ \pool -> do
    a <- runDb pool (createWorld cfg)
    b <- runDb pool (createWorld cfg)
    runDb pool (inWorld a (void (runStep "outage")))
    (ia, ib, ip) <-
      (,,)
        <$> runDb pool (inWorld a (count ([] :: [Filter Incident])))
        <*> runDb pool (inWorld b (count ([] :: [Filter Incident])))
        <*> runDb pool (count ([] :: [Filter Incident]))
    (ia, ib, ip) `shouldBe` (1, 0, 0)
    users <- runDb pool (inWorld b (count ([] :: [Filter AppUser])))
    users `shouldSatisfy` (> 5)

  it "reports a world that doesn't exist" $ \pool -> do
    w <- newWorldId
    runDb pool (enterWorld w) `shouldReturn` False

  it "caps the number of worlds, evicting the least recently used" $ \pool -> do
    ws <- mapM (const (runDb pool (createWorld cfg))) [1 .. 4 :: Int]
    live <- runDb pool schemas
    length live `shouldBe` 3
    runDb pool (enterWorld (head ws)) `shouldReturn` False
    runDb pool (enterWorld (last ws)) `shouldReturn` True

  it "drops idle worlds when a new one is created" $ \pool -> do
    old <- runDb pool (createWorld cfg)
    runDb pool (rawExecute "UPDATE public.demo_world SET last_seen_at = now() - interval '3 hours'" [])
    _ <- runDb pool (createWorld cfg)
    runDb pool (enterWorld old) `shouldReturn` False

  describe "HTTP in public-demo mode" $ do
    let withApi pool k = do
          lim <- newLimiter
          testWithApplication (pure (app (Env pool (Just (PublicDemo cfg lim ["https://demo.example"]))))) k
        req port method path world = do
          r0 <- H.parseRequest ("http://127.0.0.1:" <> show port <> path)
          pure r0 {H.method = method, H.requestHeaders = [("X-Demo-User", "halcyon-priya")] <> [("X-Demo-World", encodeUtf8 w) | Just w <- [world]]}
        call m r = (\resp -> (statusCode (H.responseStatus resp), H.responseBody resp)) <$> H.httpLbs r m
    it "issues worlds and scopes every request to one" $ \pool -> withApi pool $ \port -> do
      m <- H.newManager H.defaultManagerSettings
      (s, body) <- call m =<< req port "POST" "/api/worlds" Nothing
      s `shouldBe` 200
      let Just (Object o) = decode body :: Maybe Value
          Just (String w) = KM.lookup "worldId" o
      (fst <$> (call m =<< req port "GET" "/api/customer/overview" Nothing)) `shouldReturn` 400
      (fst <$> (call m =<< req port "GET" "/api/customer/overview" (Just "not-a-world"))) `shouldReturn` 400
      (fst <$> (call m =<< req port "GET" "/api/customer/overview" (Just w))) `shouldReturn` 200
      (fst <$> (call m =<< req port "POST" "/api/simulation/steps/outage" (Just w))) `shouldReturn` 200
      hook <- req port "POST" "/api/webhooks/mercury" (Just w)
      (fst <$> call m hook {H.requestHeaders = ("Content-Type", "application/json") : H.requestHeaders hook, H.requestBody = H.RequestBodyLBS "{}"}) `shouldReturn` 404
      -- The shared schema is untouched by the visitor's step.
      runDb pool (count ([] :: [Filter Incident])) `shouldReturn` 0
      runDb pool (rawExecute "DELETE FROM public.demo_world" [])
      (fst <$> (call m =<< req port "GET" "/api/customer/overview" (Just w))) `shouldReturn` 410
    it "rate-limits world creation per client" $ \pool -> withApi pool $ \port -> do
      m <- H.newManager H.defaultManagerSettings
      codes <- mapM (const (fst <$> (call m =<< req port "POST" "/api/worlds" Nothing))) [1 .. 22 :: Int]
      codes `shouldBe` replicate 20 200 <> [429, 429]
