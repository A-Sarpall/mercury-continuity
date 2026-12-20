{-# OPTIONS_GHC -Wno-incomplete-uni-patterns #-}
module EventsSpec (spec) where

import Continuity.Actions qualified as A
import Continuity.App
import Continuity.Events
import Continuity.Model
import Continuity.Simulation.Seed (uid, utc)
import Data.Aeson (Value (..), encode, toJSON)
import Data.ByteString.Lazy qualified as BL
import Data.Either (isLeft, isRight)
import Data.Text (Text)
import Database.Persist
import Test.Hspec
import TestDb

kestrel :: Text
kestrel = uid ["halcyon", "txn", "kestrel-2231"]

ev :: Int -> [(Text, Value)] -> Value
ev v = A.updateEvent kestrel v (utc 2026 12 9 12 0)

outcome :: Value -> DB Text
outcome e = irOutcome <$> A.deliver e

spec :: Spec
spec = around withDb $ do
  it "ignores a redelivered event instead of applying it twice" $ \pool -> do
    (o1, o2, t, hist) <- runDb pool $ do
      o1 <- outcome (ev 2 [("status", "sent")])
      o2 <- outcome (ev 2 [("status", "sent")])
      t <- get (TxnKey kestrel)
      hist <- count [StatusHistoryTxnId ==. TxnKey kestrel]
      pure (o1, o2, t, hist)
    (o1, o2) `shouldBe` ("applied", "duplicate_delivery")
    fmap txnStatus t `shouldBe` Just "sent"
    hist `shouldBe` 2 -- seed row + one transition, not two
  it "applies out-of-order events field by field" $ \pool -> do
    (outs, t) <- runDb pool $ do
      a <- outcome (ev 3 [("status", "sent"), ("postedAt", toJSON (utc 2026 12 9 13 0))])
      b <- outcome (ev 2 [("note", "Processed manually"), ("status", "pending")])
      t <- get (TxnKey kestrel)
      pure ([a, b], t)
    outs `shouldBe` ["applied", "partially_applied"]
    fmap txnStatus t `shouldBe` Just "sent" -- the late v2 status never overwrites v3
    fmap txnNote t `shouldBe` Just (Just "Processed manually") -- but its other field still lands
  it "treats an event older than every field it touches as stale" $ \pool -> do
    o <- runDb pool $ outcome (ev 3 [("status", "sent")]) >> outcome (ev 2 [("status", "pending")])
    o `shouldBe` "stale"
  it "quarantines an illegal transition with no version gap" $ \pool -> do
    (o, t) <- runDb pool $ do
      _ <- outcome (ev 2 [("status", "cancelled")])
      o <- outcome (ev 3 [("status", "sent")])
      t <- get (TxnKey kestrel)
      pure (o, t)
    o `shouldBe` "quarantined"
    fmap txnStatus t `shouldBe` Just "cancelled"
  it "defers an illegal-looking transition across a version gap, then replays it" $ \pool -> do
    (o1, o2, t) <- runDb pool $ do
      o1 <- outcome (ev 3 [("status", "reversed")]) -- pending -> reversed skips v2
      r <- A.deliver (ev 2 [("status", "sent")]) -- the missing version arrives
      t <- get (TxnKey kestrel)
      pure (o1, (irOutcome r, irReplayed r), t)
    o1 `shouldBe` "deferred"
    fst o2 `shouldBe` "applied"
    length (snd o2) `shouldBe` 1
    fmap txnStatus t `shouldBe` Just "reversed"
  it "defers updates that arrive before their create, then replays them" $ \pool -> do
    (o1, t) <- runDb pool $ do
      let tid = "00000000-0000-0000-0000-00000000abcd"
      o1 <- outcome (A.updateEvent tid 2 (utc 2026 12 9 12 0) [("status", "sent")])
      _ <-
        A.deliver . A.createEvent $
          A.NewTxn tid (uid ["halcyon", "account", "operating"]) Nothing "Late Vendor" (-100) "externalTransfer" "ach" (utc 2026 12 9 11 0) (utc 2026 12 9 20 0) "INV-90001"
      t <- get (TxnKey tid)
      pure (o1, t)
    o1 `shouldBe` "deferred"
    fmap txnStatus t `shouldBe` Just "sent"
  it "rejects bad signatures and stale timestamps" $ \_ -> do
    let body = BL.toStrict (encode (ev 2 [("status", "sent")]))
        good = sign "secret" 1000 body
    verifySignature "secret" 1000 body (Just good) `shouldSatisfy` isRight
    verifySignature "other" 1000 body (Just good) `shouldSatisfy` isLeft
    verifySignature "secret" 1000 (body <> " ") (Just good) `shouldSatisfy` isLeft
    verifySignature "secret" 2000 body (Just good) `shouldSatisfy` isLeft
    verifySignature "secret" 1000 body Nothing `shouldSatisfy` isLeft
