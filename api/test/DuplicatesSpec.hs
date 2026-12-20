{-# OPTIONS_GHC -Wno-incomplete-uni-patterns #-}
module DuplicatesSpec (spec) where

import Continuity.Domain.Duplicates
import Continuity.Money
import Data.Maybe (isJust, isNothing)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time
import Test.Hspec

at :: Int -> Int -> Int -> UTCTime
at m d h = UTCTime (fromGregorian 2026 m d) (secondsToDiffTime (fromIntegral h * 3600))

pay :: Text -> Rail -> Text -> UTCTime -> Text -> PaymentFacts
pay pid rail status created ref =
  PaymentFacts
    { pfId = pid
    , pfAmount = Cents 4825000
    , pfCounterpartyId = Just "kestrel"
    , pfCounterpartyName = "Kestrel Machining Co."
    , pfDestination = Just "fp-kestrel"
    , pfRail = rail
    , pfStatus = status
    , pfCreatedAt = created
    , pfReference = ref
    , pfObligationId = Nothing
    , pfIncidentAffected = False
    }

eval :: PaymentFacts -> PaymentFacts -> Maybe Match
eval = evaluatePair defaultConfig []

signals :: Match -> [Text]
signals = map signal . reasons

spec :: Spec
spec = do
  describe "incident replacement pattern" $ do
    let wire = (pay "w" DomesticWire "pending" (at 12 8 15) "INV-2231 machined chassis parts") {pfIncidentAffected = True}
        ach = pay "a" Ach "pending" (at 12 9 19) "INV-2231 resent by ACH"
    it "flags a delayed wire re-sent by ACH as a high-confidence duplicate" $ do
      let Just m = eval wire ach
      confidence m `shouldBe` "high"
      all (`elem` signals m) ["recipient", "amount", "reference", "replacement_pattern"] `shouldBe` True
      conditional m `shouldBe` False
    it "explains every point of the score" $ do
      let Just m = eval wire ach
      all (\r -> points r /= 0) (reasons m) `shouldBe` True
    it "is order-independent" $ do
      let Just m1 = eval wire ach
          Just m2 = eval ach wire
      (pairKey m1, score m1) `shouldBe` (pairKey m2, score m2)
    it "stops flagging once the original can no longer move money" $
      eval wire {pfStatus = "cancelled"} ach `shouldSatisfy` isNothing

  describe "cancelled payroll drawdown" $ do
    let drawdown = (pay "d" WireDrawdown "cancelled" (at 12 9 14) "PR-2026-12-10 payroll funding") {pfIncidentAffected = True}
        ach = pay "a" Ach "pending" (at 12 9 18) "PR-2026-12-10 payroll funding (replaces cancelled drawdown)"
    it "flags a manual payment after a cancelled drawdown as a conditional, medium risk" $ do
      let Just m = eval drawdown ach
      conditional m `shouldBe` True
      confidence m `shouldBe` "medium"
      score m `shouldSatisfy` (< highThreshold defaultConfig)
      signals m `shouldContain` ["originator_retry"]
    it "does not claim a cancelled original will still complete" $ do
      let Just m = eval drawdown ach
      map detail (reasons m) `shouldSatisfy` all (not . T.isInfixOf "still completes")

  describe "legitimate payments are not flagged" $ do
    it "ignores monthly rent of the same amount" $ do
      let rent m = (pay ("r" <> T.pack (show m)) Ach "sent" (at m 1 14) "Rent Suite 400") {pfCounterpartyId = Just "landlord", pfDestination = Just "fp-l"}
      findDuplicates defaultConfig [rent 9, rent 10] [rent 11, rent 12] `shouldBe` []
    it "ignores a biweekly contractor even with a short history" $ do
      let jun pid d = (pay pid Ach "sent" d "Contract design services") {pfCounterpartyId = Just "jun", pfDestination = Just "fp-j"}
          history = [jun "j0" (at 10 31 15)]
      findDuplicates defaultConfig history [jun "j1" (at 11 14 15), jun "j2" (at 11 28 15)] `shouldBe` []
    it "ignores equal amounts that cite different invoices" $
      eval (pay "a" Ach "sent" (at 12 2 16) "INV-D-0412 batch 31") (pay "b" Ach "sent" (at 12 5 16) "INV-D-0419 batch 32")
        `shouldSatisfy` isNothing
    it "ignores different recipients" $
      eval (pay "a" Ach "pending" (at 12 9 15) "INV-1") (pay "b" Ach "pending" (at 12 9 16) "INV-1") {pfCounterpartyId = Just "other", pfDestination = Nothing, pfCounterpartyName = "Other Vendor"}
        `shouldSatisfy` isNothing
    it "ignores payments far apart in time" $
      eval (pay "a" Ach "sent" (at 11 1 15) "") (pay "b" Ach "sent" (at 12 1 15) "") `shouldSatisfy` isNothing

  describe "matching signals" $ do
    it "matches amounts that differ by a wire fee" $ do
      let a = pay "a" DomesticWire "pending" (at 12 9 15) "INV-2231"
          b = (pay "b" Ach "pending" (at 12 9 16) "INV-2231") {pfAmount = Cents 4822500}
      let Just m = eval a b
      [points r | r <- reasons m, signal r == "amount"] `shouldBe` [15]
      any (T.isInfixOf "$25.00" . detail) (reasons m) `shouldBe` True
    it "matches recipients by normalized name when records differ" $ do
      let a = (pay "a" DomesticWire "pending" (at 12 9 15) "INV-2231") {pfCounterpartyId = Just "c1", pfDestination = Nothing}
          b = (pay "b" Ach "pending" (at 12 9 16) "INV-2231") {pfCounterpartyId = Just "c2", pfDestination = Nothing, pfCounterpartyName = "KESTREL MACHINING, INC."}
      eval a b `shouldSatisfy` isJust

  describe "normalization" $ do
    it "normalizes legal suffixes and punctuation" $
      normalizeName "Kestrel Machining Co." `shouldBe` normalizeName "KESTREL MACHINING, INC"
    it "extracts invoice-like references, ignoring years" $ do
      referenceTokens "INV-2231 parts" `shouldBe` Set.fromList ["INV2231"]
      referenceTokens "inv2231" `shouldBe` referenceTokens "INV-2231"
      referenceTokens "Rent 09/2026" `shouldBe` Set.empty
    it "recognizes regular series" $ do
      recurringCadence [at 10 31 0, at 11 14 0, at 11 28 0] `shouldBe` Just 14
      recurringCadence [at 11 1 0, at 11 2 0, at 11 20 0] `shouldBe` Nothing
