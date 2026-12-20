module ImpactSpec (spec) where

import Continuity.Domain.Impact
import Continuity.Money
import Data.Time
import Test.Hspec

at :: Int -> Int -> UTCTime
at d h = UTCTime (fromGregorian 2026 12 d) (secondsToDiffTime (fromIntegral h * 3600))

scope :: Scope
scope = Scope ["choice"] ["domestic_wire", "international_wire", "wire_drawdown"] [] ["outgoing", "incoming"] (at 8 15) Nothing

wire :: TxnFacts
wire = TxnFacts "choice" "domestic_wire" "outgoing" "pending" (Cents (-4825000)) (at 8 15) (Just (at 8 21)) Nothing Nothing

spec :: Spec
spec = do
  it "marks an in-scope pending payment as at risk (estimated) before it is late" $
    fmap irImpact (classify scope (at 8 18) wire) `shouldBe` Just ImpactAtRisk
  it "marks it delayed (confirmed) once past expected delivery" $ do
    let Just r = classify scope (at 9 12) wire
    (irImpact r, irCertainty r) `shouldBe` (ImpactDelayed, Confirmed)
  it "says processing resumed when the rail is restored" $ do
    let Just r = classify scope {scopeRestored = ["domestic_wire"]} (at 9 12) wire
    irExplanation r `shouldSatisfy` (/= "")
  it "marks cancellations during the window as confirmed" $
    fmap irImpact (classify scope (at 9 12) wire {tfStatus = "cancelled", tfFailedAt = Just (at 9 11)}) `shouldBe` Just ImpactCancelled
  it "marks late completions" $
    fmap irImpact (classify scope (at 14 16) wire {tfStatus = "sent", tfPostedAt = Just (at 14 15)}) `shouldBe` Just ImpactCompletedLate
  it "ignores other partner banks, rails and directions" $ do
    classify scope (at 9 12) wire {tfBank = "column"} `shouldBe` Nothing
    classify scope (at 9 12) wire {tfRail = "ach"} `shouldBe` Nothing
    classify scope {scopeDirections = ["incoming"]} (at 9 12) wire `shouldBe` Nothing
  it "ignores payments settled before the incident began" $
    classify scope (at 9 12) wire {tfStatus = "sent", tfCreatedAt = at 7 10, tfPostedAt = Just (at 7 12)} `shouldBe` Nothing
  it "ignores payments created after the incident window closed" $
    classify scope {scopeEnd = Just (at 10 0)} (at 12 0) wire {tfCreatedAt = at 11 9} `shouldBe` Nothing
  it "ignores on-time completions" $
    classify scope (at 9 12) wire {tfStatus = "sent", tfPostedAt = Just (at 8 20)} `shouldBe` Nothing
