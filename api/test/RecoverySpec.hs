{-# OPTIONS_GHC -Wno-incomplete-uni-patterns #-}
module RecoverySpec (spec) where

import Continuity.Domain.Recovery
import Continuity.Money
import Data.Map.Strict qualified as Map
import Data.Time
import Test.Hspec

at :: Int -> Int -> UTCTime
at d h = UTCTime (fromGregorian 2026 12 d) (secondsToDiffTime (fromIntegral h * 3600))

now :: UTCTime
now = at 9 18

drawdown, ach :: TxnView
drawdown = TxnView "dd" "Ledgerline Payroll" (Cents (-21248017)) "wire_drawdown" "cancelled" True (Just "pr") (Just (at 9 20)) (at 9 14)
ach = TxnView "ach" "Ledgerline Payroll" (Cents (-21248017)) "ach" "pending" True (Just "pr") (Just (at 10 14)) (at 9 18)

payroll, payroll2 :: ObligationView
payroll = ObligationView "pr" "payroll_run" "Payroll for Dec 10" "PR-2026-12-10" (at 10 14) "ledgerline" "Ledgerline Payroll"
payroll2 = payroll {ovId = "pr2", ovDueAt = at 24 14, ovReference = "PR-2026-12-24"}

spec :: Spec
spec = do
  it "asks the customer to pay another way when a payroll drawdown is cancelled" $ do
    let ts = generate now (Map.fromList [("dd", drawdown)]) (Map.fromList [("pr", payroll)]) [ImpactView "dd" "cancelled"] [] []
    map tsKind ts `shouldBe` ["review_cancelled"]
    map tsPriority ts `shouldBe` [1]
    map tsDueAt ts `shouldBe` [Just (at 10 14)]
  it "marks 'pay another way' done once a replacement exists, and asks to confirm receipt" $ do
    let ts = generate now (Map.fromList [("dd", drawdown), ("ach", ach)]) (Map.fromList [("pr", payroll)]) [ImpactView "dd" "cancelled"] [] []
    map (\t -> (tsKey t, tsSatisfied t)) ts `shouldBe` [("confirm_replacement:dd", False), ("review_cancelled:dd", True)]
  it "routes cancellation of a confirmed, still-queued duplicate to Mercury" $ do
    let wire = TxnView "w" "Kestrel" (Cents (-4825000)) "domestic_wire" "pending" True Nothing (Just (at 8 21)) (at 8 15)
        acht = TxnView "a" "Kestrel" (Cents (-4825000)) "ach" "sent" True Nothing (Just (at 10 14)) (at 9 19)
        dup s = DuplicateView "d1" s "w" "a" "Kestrel" (Cents 4825000) (Just "priya") False
        txns = Map.fromList [("w", wire), ("a", acht)]
    map (\t -> (tsKind t, tsOwner t, tsSatisfied t)) (generate now txns Map.empty [] [dup "confirmed"] [])
      `shouldBe` [("cancel_duplicate", "mercury", False), ("review_duplicate", "customer", True)]
    map tsKind (generate now txns Map.empty [] [dup "open"] []) `shouldBe` ["review_duplicate"]
  it "never asks Mercury to cancel the replacement in a confirmed conditional pair" $ do
    let ts = generate now (Map.fromList [("dd", drawdown), ("ach", ach)]) (Map.fromList [("pr", payroll)]) [ImpactView "dd" "cancelled"]
               [DuplicateView "d2" "confirmed" "dd" "ach" "Ledgerline Payroll" (Cents 21248017) (Just "priya") True] []
    map tsKind ts `shouldContain` ["prevent_reattempt"]
    filter ((== "cancel_duplicate") . tsKind) ts `shouldBe` []
    [tsOwner t | t <- ts, tsKind t == "prevent_reattempt"] `shouldBe` ["customer"]
  describe "cancellationTarget" $ do
    let orig = TxnView "w" "Kestrel" (Cents (-4825000)) "domestic_wire" "pending" True Nothing Nothing (at 8 15)
        repl = orig {tvId = "a", tvRail = "ach", tvCreatedAt = at 9 19}
    it "stops the original queued payment, whichever argument order" $ do
      tvId <$> cancellationTarget False orig repl `shouldBe` Just "w"
      tvId <$> cancellationTarget False repl orig `shouldBe` Just "w"
    it "stops the pending replacement if the original already went out" $
      tvId <$> cancellationTarget False orig {tvStatus = "sent"} repl `shouldBe` Just "a"
    it "never targets anything in a conditional pair" $
      tvId <$> cancellationTarget True orig {tvStatus = "cancelled"} repl `shouldBe` Nothing
    it "has nothing to stop once both settled" $
      tvId <$> cancellationTarget False orig {tvStatus = "sent"} repl {tvStatus = "sent"} `shouldBe` Nothing
  it "asks for a refund once both duplicate payments settled" $ do
    let wire = TxnView "w" "Kestrel" (Cents (-4825000)) "domestic_wire" "sent" True Nothing Nothing (at 8 15)
        acht = wire {tvId = "a", tvRail = "ach"}
        ts = generate now (Map.fromList [("w", wire), ("a", acht)]) Map.empty [] [DuplicateView "d1" "confirmed" "w" "a" "Kestrel" (Cents 4825000) Nothing False] []
    map tsKind ts `shouldContain` ["request_refund"]
  it "reminds the customer to restore a lowered drawdown limit before the next payroll" $ do
    let ts = generate (at 15 15) Map.empty (Map.fromList [("pr2", payroll2)]) [] [] [AuthorizationView "auth" "ledgerline" "Ledgerline Payroll" (Cents 1) (Cents 30000000)]
    map tsKind ts `shouldBe` ["restore_authorization"]
    map tsDueAt ts `shouldBe` [Just (at 22 14)]
    map tsPriority ts `shouldBe` [1]
  it "asks Mercury to expedite a delayed payment whose obligation is due within two days" $ do
    let wire = TxnView "w" "Brightway" (Cents (-3178000)) "international_wire" "pending" True (Just "po") (Just (at 9 15)) (at 8 14)
        po = ObligationView "po" "bill" "Production deposit" "PO-5512" (at 11 9) "bw" "Brightway"
        ts = generate now (Map.fromList [("w", wire)]) (Map.fromList [("po", po)]) [ImpactView "w" "delayed"] [] []
    map (\t -> (tsKind t, tsOwner t)) ts `shouldBe` [("expedite", "mercury")]
  it "creates nothing for unaffected customers" $
    generate now Map.empty Map.empty [] [] [] `shouldBe` []
  it "is deterministic" $ do
    let run = generate now (Map.fromList [("dd", drawdown), ("ach", ach)]) (Map.fromList [("pr", payroll)]) [ImpactView "dd" "cancelled"] [] []
    run `shouldBe` run
