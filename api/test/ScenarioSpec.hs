{-# OPTIONS_GHC -Wno-incomplete-uni-patterns #-}
module ScenarioSpec (spec) where

import Continuity.Actions qualified as A
import Continuity.App
import Continuity.Model
import Continuity.Services (recomputeAll)
import Continuity.Simulation.Scenario
import Continuity.Simulation.Seed (uid)
import Continuity.Views qualified as V
import Control.Monad (forM_)
import Data.Text (Text)
import Database.Persist
import Test.Hspec
import TestDb

user :: Text -> DB A.Actor
user k = maybe (error "no user") id <$> getEntity (AppUserKey k)

-- | Run every not-yet-completed step up to and including @final@.
runThrough :: Text -> DB ()
runThrough final = do
  (_, done) <- stepState
  let go [] = pure ()
      go (s : rest)
        | stepKey s `elem` done = go rest
        | otherwise = runStep (stepKey s) >> if stepKey s == final then pure () else go rest
  go steps

openCases :: Text -> DB [DuplicateCase]
openCases org = map entityVal <$> selectList [DuplicateCaseOrgId ==. OrganizationKey org, DuplicateCaseStatus ==. "open"] [Desc DuplicateCaseScore]

openTasks :: Text -> DB [RecoveryTask]
openTasks org = map entityVal <$> selectList [RecoveryTaskOrgId ==. OrganizationKey org, RecoveryTaskStatus ==. "open"] []

status :: Int -> AppError -> Bool
status s e = errStatus e == s

kestrelWire :: Text
kestrelWire = uid ["halcyon", "txn", "kestrel-2231"]

spec :: Spec
spec = around withDb $ do
  it "starts with no incidents, duplicates or tasks" $ \pool -> do
    (i, c, t) <- runDb pool ((,,) <$> count ([] :: [Filter Incident]) <*> count ([] :: [Filter DuplicateCase]) <*> count ([] :: [Filter RecoveryTask]))
    (i, c, t) `shouldBe` (0, 0, 0)

  it "flags only real risks: replacements, not rent, contractors or separate invoices" $ \pool -> do
    cases <- runDb pool (runThrough "duplicate_request" >> openCases "halcyon")
    map duplicateCaseConfidence cases `shouldBe` ["high", "medium"]
    map duplicateCaseConditional cases `shouldBe` [False, True]
    tallgrass <- runDb pool (openCases "tallgrass")
    length tallgrass `shouldBe` 1

  it "never affects the customer whose accounts are at the unaffected bank" $ \pool -> do
    n <- runDb pool (runThrough "full_restoration" >> count [IncidentImpactOrgId ==. OrganizationKey "orbital"])
    n `shouldBe` 0

  it "creates a payroll task when the drawdown is cancelled" $ \pool -> do
    ts <- runDb pool (runThrough "drawdown_cancelled" >> openTasks "halcyon")
    map recoveryTaskKind ts `shouldContain` ["review_cancelled"]

  it "requires steps in order" $ \pool ->
    runDb pool (runStep "full_restoration") `shouldThrow` status 409

  it "is idempotent under recomputation" $ \pool -> do
    (a, b) <- runDb pool $ do
      runThrough "partial_restoration"
      let snapshot = (,,) <$> count ([] :: [Filter RecoveryTask]) <*> count ([] :: [Filter DuplicateCase]) <*> count ([] :: [Filter IncidentImpact])
      x <- snapshot
      recomputeAll >> recomputeAll
      y <- snapshot
      pure (x, y)
    a `shouldBe` b

  it "credits the operator who stopped the queued wire on the checklist" $ \pool -> do
    (st, by) <- runDb pool $ do
      runThrough "duplicate_request"
      priya <- user "halcyon-priya"
      cs <- selectList [DuplicateCaseOrgId ==. OrganizationKey "halcyon", DuplicateCaseConditional ==. False] []
      forM_ cs $ \(Entity (DuplicateCaseKey cid) _) -> A.decideDuplicate priya cid "confirmed" Nothing
      sam <- user "ops-sam"
      A.opsCancelTransaction sam kestrelWire "Customer-confirmed duplicate"
      Just (Entity _ tk) <- selectFirst [RecoveryTaskOrgId ==. OrganizationKey "halcyon", RecoveryTaskKind ==. "cancel_duplicate"] []
      pure (recoveryTaskStatus tk, recoveryTaskCompletedBy tk)
    (st, by) `shouldBe` ("done", Just "ops-sam")
  it "prevents a double payment when the customer confirms and Mercury cancels the queued wire" $ \pool -> do
    (caseStatus, wireStatus, refunds) <- runDb pool $ do
      runThrough "duplicate_request"
      priya <- user "halcyon-priya"
      sam <- user "ops-sam"
      (c : _) <- selectList [DuplicateCaseOrgId ==. OrganizationKey "halcyon", DuplicateCaseConfidence ==. "high"] []
      A.decideDuplicate priya (unDuplicateCaseKey (entityKey c)) "confirmed" (Just "Same invoice")
      A.opsCancelTransaction sam kestrelWire "Customer confirmed duplicate of ACH payment"
      runThrough "full_restoration"
      c' <- get (entityKey c)
      w <- get (TxnKey kestrelWire)
      r <- count [RecoveryTaskOrgId ==. OrganizationKey "halcyon", RecoveryTaskKind ==. "request_refund"]
      pure (fmap duplicateCaseStatus c', fmap txnStatus w, r)
    caseStatus `shouldBe` Just "resolved"
    wireStatus `shouldBe` Just "cancelled"
    refunds `shouldBe` 0

  it "completes recovery: nothing left for the customer, authorization restored" $ \pool -> do
    (customerOpen, auth, steps') <- runDb pool $ do
      forM_ steps (runStep . stepKey)
      ts <- openTasks "halcyon"
      a <- get (DrawdownAuthorizationKey (uid ["halcyon", "auth", "ledgerline"]))
      (_, done) <- stepState
      pure ([recoveryTaskTitle t | t <- ts, recoveryTaskOwner t == "customer"], a, done)
    customerOpen `shouldBe` []
    fmap drawdownAuthorizationLimitCents auth `shouldBe` Just 300_000_00
    length steps' `shouldBe` 8

  describe "authorization" $ do
    it "hides other tenants' transactions" $ \pool -> do
      runDb pool (user "fernway-daniel" >>= \a -> V.customerTransaction a kestrelWire) `shouldThrow` status 404
    it "does not let a bookkeeper decide duplicates" $ \pool ->
      runDb
        pool
        ( do
            runThrough "duplicate_request"
            marcus <- user "halcyon-marcus"
            (c : _) <- selectList [DuplicateCaseOrgId ==. OrganizationKey "halcyon"] []
            A.decideDuplicate marcus (unDuplicateCaseKey (entityKey c)) "confirmed" Nothing
        )
        `shouldThrow` status 403
    it "does not let customers into operations views" $ \pool ->
      runDb pool (user "halcyon-priya" >>= V.opsDashboard) `shouldThrow` status 403
    it "does not let an ops agent publish incidents" $ \pool ->
      runDb pool (runThrough "outage" >> user "ops-sam" >>= \a -> A.resolveIncident a incidentId "done" Nothing) `shouldThrow` status 403
    it "refuses to cancel a payment without a confirmed duplicate" $ \pool ->
      runDb pool (runThrough "outage" >> user "ops-sam" >>= \a -> A.opsCancelTransaction a kestrelWire "because") `shouldThrow` status 409
    it "never lets ops cancel the payroll replacement in a conditional pair" $ \pool -> do
      (kinds, replacement) <- runDb pool $ do
        runThrough "duplicate_request"
        priya <- user "halcyon-priya"
        Just (Entity k c) <- selectFirst [DuplicateCaseOrgId ==. OrganizationKey "halcyon", DuplicateCaseConditional ==. True] []
        A.decideDuplicate priya (unDuplicateCaseKey k) "confirmed" Nothing
        ts <- openTasks "halcyon"
        sides <- selectList [TxnId <-. [duplicateCaseTxnAId c, duplicateCaseTxnBId c], TxnStatus ==. "pending"] []
        pure ([recoveryTaskKind t | t <- ts, recoveryTaskDuplicateCaseId t == Just k], map (unTxnKey . entityKey) sides)
      kinds `shouldContain` ["prevent_reattempt"]
      kinds `shouldNotContain` ["cancel_duplicate"]
      case replacement of
        [rid] -> runDb pool (user "ops-sam" >>= \sam -> A.opsCancelTransaction sam rid "attempt") `shouldThrow` status 409
        other -> expectationFailure ("expected exactly one pending replacement, got " <> show other)
    it "does not add a third Kestrel payment when the visitor already re-sent it" $ \pool -> do
      n <- runDb pool $ do
        runThrough "manual_replacement"
        priya <- user "halcyon-priya"
        _ <- A.sendPayment priya (A.PaymentDraft (uid ["halcyon", "account", "operating"]) (uid ["halcyon", "cp", "kestrel"]) 48_250_00 "ach" "INV-2231") True
        runThrough "duplicate_request"
        count [TxnOrgId ==. OrganizationKey "halcyon", TxnCounterpartyId ==. Just (CounterpartyKey (uid ["halcyon", "cp", "kestrel"])), TxnRail ==. "ach", TxnCreatedAt >=. read "2026-12-08 00:00:00 UTC"]
      n `shouldBe` 1
    it "requires acknowledgement to send a possible duplicate" $ \pool ->
      runDb pool
        ( do
            runThrough "outage"
            priya <- user "halcyon-priya"
            A.sendPayment priya (A.PaymentDraft (uid ["halcyon", "account", "operating"]) (uid ["halcyon", "cp", "kestrel"]) 48_250_00 "ach" "INV-2231") False
        )
        `shouldThrow` status 409
