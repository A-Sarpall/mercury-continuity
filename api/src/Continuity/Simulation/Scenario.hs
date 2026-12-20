-- | The interactive demo: eight steps replaying the shape of the December
-- 8-14, 2026 Choice Financial Group disruption against synthetic customers.
--
-- Clock times and the wording of incident updates are adapted from Mercury's
-- public status page (docs/RESEARCH.md §2). Every change to money goes
-- through a signed Mercury-format event and the real ingestion pipeline, and
-- every human action goes through the same 'Continuity.Actions' functions the
-- UI uses. The simulator has no back door.
module Continuity.Simulation.Scenario
  ( Step (..)
  , steps
  , runStep
  , stepState
  , incidentId
  ) where

import Continuity.Actions qualified as A
import Continuity.App
import Continuity.Events qualified as Ev
import Continuity.Json
import Continuity.Model
import Continuity.Services (recomputeAll)
import Continuity.Simulation.Seed
import Control.Monad (forM, forM_, unless, when)
import Data.Aeson (Value, object, toJSON, (.=))
import Data.IORef
import Data.List (sortOn)
import Data.Maybe (catMaybes)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime)
import Database.Esqueleto.Experimental qualified as E
import Database.Persist
import Control.Monad.IO.Class (liftIO)

data Step = Step
  { stepKey :: Text
  , stepTitle :: Text
  , stepDescription :: Text
  , stepClock :: Text -- ^ the simulated time this step represents (ET)
  }

steps :: [Step]
steps =
  [ Step "outage" "Partner bank outage" "Wires, drawdowns, checks and internal transfers stop processing for accounts at Choice Financial Group. Operations publishes the incident." "Tue Dec 8, 12:24 PM ET"
  , Step "intl_delay" "Delayed international wire" "Fernway's production deposit to its overseas manufacturer misses its expected delivery, as does Halcyon's supplier wire." "Wed Dec 9, 11:20 AM ET"
  , Step "drawdown_cancelled" "Cancelled payroll drawdown" "Wire drawdowns scheduled for Dec 8-9 are cancelled. Halcyon's payroll provider was pulling $212,480.17 for Thursday's payroll." "Wed Dec 9, 11:35 AM ET"
  , Step "manual_replacement" "Manual replacement payment" "Following guidance to send urgent payments by ACH, Halcyon pays its payroll provider directly." "Wed Dec 9, 1:15 PM ET"
  , Step "duplicate_request" "Duplicate payment request" "Halcyon and Tallgrass re-send delayed vendor payments by ACH while the originals are still queued. Mercury then warns customers not to send duplicates." "Wed Dec 9, 2:30 PM ET"
  , Step "partial_restoration" "Partial service restoration" "International and incoming wires recover. Customers are told to lower drawdown limits to $0.01. Includes an out-of-order and a re-delivered webhook." "Thu Dec 10, 7:55 PM to Fri Dec 11, 3:01 PM ET"
  , Step "full_restoration" "Complete service restoration" "The queued backlog processes, including any original payments nobody stopped, and the incident is resolved." "Mon Dec 14, 10:42 AM ET"
  , Step "customer_recovery" "Completed customer recovery" "Halcyon's CFO works through the recovery checklist until nothing is outstanding." "Tue Dec 15, 10:00 AM ET"
  ]

incidentId :: Text
incidentId = "inc-choice-2026-12"

stepState :: DB (UTCTime, [Text])
stepState = do
  s <- get (SimulationStateKey 1)
  pure $ maybe (startTime, []) (\x -> (simulationStateNow x, unJSONB (simulationStateCompletedSteps x))) s

setClock :: UTCTime -> DB ()
setClock t = update (SimulationStateKey 1) [SimulationStateNow =. t]

actor :: Text -> DB A.Actor
actor k = maybe (notFound ("demo user " <> k)) pure =<< getEntity (AppUserKey k)

type Log = IORef [Value]

note :: Log -> Text -> DB ()
note lg t = liftIO (modifyIORef' lg (object ["kind" .= ("note" :: Text), "text" .= t] :))

logEvent :: Log -> Text -> Ev.IngestResult -> DB ()
logEvent lg label r =
  liftIO $
    modifyIORef' lg $
      ( object
          [ "kind" .= ("event" :: Text)
          , "text" .= label
          , "eventId" .= Ev.irEventId r
          , "outcome" .= Ev.irOutcome r
          , "detail" .= Ev.irDetail r
          , "replayed" .= Ev.irReplayed r
          ]
          :
      )

-- | Run one step. Steps must run in order; a completed step cannot rerun.
runStep :: Text -> DB [Value]
runStep key = do
  (_, done) <- stepState
  let pendingSteps = [s | s <- steps, stepKey s `notElem` done]
  case pendingSteps of
    [] -> conflict "The scenario is complete. Reset the demo to run it again."
    (next : _) -> do
      unless (stepKey next == key) $
        conflict ("Run the steps in order. Next step: " <> stepTitle next <> ".")
      lg <- liftIO (newIORef [])
      run key lg
      recomputeAll
      update (SimulationStateKey 1) [SimulationStateCompletedSteps =. JSONB (done ++ [key])]
      reverse <$> liftIO (readIORef lg)

-- Queries over Choice-held transactions ---------------------------------------

choiceTxns :: [Text] -> [Text] -> DB [Entity Txn]
choiceTxns statuses railsIn = do
  rows <- E.select $ do
    (t E.:& a) <- E.from $ E.table @Txn `E.innerJoin` E.table @Account `E.on` (\(t E.:& a) -> t E.^. TxnAccountId E.==. a E.^. AccountId)
    E.where_ (a E.^. AccountPartnerBankId E.==. E.val (PartnerBankKey choice))
    E.where_ (t E.^. TxnStatus `E.in_` E.valList statuses)
    E.where_ (t E.^. TxnRail `E.in_` E.valList railsIn)
    E.orderBy [E.asc (t E.^. TxnCreatedAt), E.asc (t E.^. TxnId)]
    pure t
  pure rows

-- | ACH is unaffected by the incident: settle every pending ACH payment whose
-- expected delivery has passed, as the network normally would.
settleDueAch :: Log -> DB ()
settleDueAch lg = do
  now <- getNow
  due <- selectList [TxnStatus ==. "pending", TxnRail ==. "ach", TxnEstimatedDeliveryDate <=. Just now] [Asc TxnCreatedAt]
  forM_ due $ \(Entity (TxnKey tid) _) -> A.settleTxn tid
  unless (null due) (note lg (T.pack (show (length due)) <> " ACH payment(s) settled normally (ACH was never affected)."))

-- Steps --------------------------------------------------------------------------------

disruptedRails :: [Text]
disruptedRails = ["domestic_wire", "international_wire", "wire_drawdown", "check", "internal"]

run :: Text -> Log -> DB ()
run "outage" lg = do
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 8 17 24)
  _ <-
    A.createIncident
      jordan
      A.IncidentDraft
        { A.idTitle = "Payment processing disrupted for accounts at Choice Financial Group"
        , A.idSummary = "An issue with one of the partner bank's payment vendors is delaying wires, wire drawdowns, checks sent through Mercury, and transfers between Choice accounts. ACH is not affected."
        , A.idSeverity = "major"
        , A.idBanks = [choice]
        , A.idRails = disruptedRails
        , A.idDirections = ["outgoing", "incoming"]
        , A.idWindowStart = utc 2026 12 8 15 30
        , A.idWindowEnd = Nothing
        }
      "We're investigating delays to domestic and international wires for accounts held at Choice Financial Group. No action is needed from you at this time."
      (Just incidentId)
  note lg "Incident published by Jordan Ellis (incident lead). Every customer's exposure is recomputed against the new scope."
  setClock (utc 2026 12 8 19 41)
  A.publishUpdate jordan incidentId "identified"
    "We've identified the cause. Incoming and outgoing domestic and international wires, Treasury transfers, checks sent through Mercury, and internal transfers between Choice accounts are affected."
    (Just "Do not retry transactions.") Nothing
  note lg "Update published: cause identified; customers asked not to retry."
run "intl_delay" lg = do
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 9 16 20)
  A.publishUpdate jordan incidentId "identified"
    "Some urgent outgoing domestic wires are being processed manually through Support. We're working on a fix for international wires."
    (Just "For an urgent wire, contact Support with the amount, recipient, transaction link and deadline.") Nothing
  note lg "Clock advanced past the expected delivery of Halcyon's Kestrel wire and Fernway's international wire: both are now confirmed delayed, not just at risk."
  note lg "Fernway's production deposit is due in under 2 days, so an expedite task is routed to Mercury operations."
run "drawdown_cancelled" lg = do
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 9 16 35)
  payrolls <- selectList [ObligationKind ==. "payroll_run", ObligationReference ==. "PR-2026-12-10"] [Asc ObligationOrgId]
  forM_ payrolls $ \(Entity _ o) -> do
    auths <- selectList [DrawdownAuthorizationOrgId ==. obligationOrgId o, DrawdownAuthorizationCounterpartyId ==. obligationCounterpartyId o] []
    forM_ auths $ \(Entity _ auth) -> do
      acct <- get (drawdownAuthorizationAccountId auth)
      let orgT = unOrganizationKey (obligationOrgId o)
          tid = uid [orgT, "txn", "drawdown-pr-1210"]
          atChoice = fmap accountPartnerBankId acct == Just (PartnerBankKey choice)
      r1 <-
        A.deliver . A.createEvent $
          A.NewTxn
            { A.ntId = tid
            , A.ntAccount = unAccountKey (drawdownAuthorizationAccountId auth)
            , A.ntCounterpartyId = Just (unCounterpartyKey (obligationCounterpartyId o))
            , A.ntCounterpartyName = "Ledgerline Payroll"
            , A.ntAmount = negate (obligationAmountCents o)
            , A.ntKind = "exogenousWireDrawdown"
            , A.ntRail = "wire_drawdown"
            , A.ntCreatedAt = utc 2026 12 9 14 0
            , A.ntEta = utc 2026 12 9 20 0
            , A.ntMemo = "PR-2026-12-10 payroll funding"
            }
      when (orgT == "halcyon") (logEvent lg "Ledgerline Payroll requests a $212,480.17 drawdown from Halcyon (transaction.created)" r1)
      r2 <-
        if atChoice
          then A.cancelTxn tid "Wire drawdowns scheduled for Dec 8-9 were cancelled because of the partner bank disruption."
          else A.settleTxn tid
      when (orgT == "halcyon") (logEvent lg "Drawdown cancelled by the partner bank (transaction.updated: status -> cancelled)" r2)
  A.publishUpdate jordan incidentId "identified"
    "ACH is not affected. We are cancelling wire drawdowns scheduled for December 8 and 9 and notifying impacted customers. Payments already initiated will be processed once service is restored."
    (Just "If a drawdown was cancelled, please send the payment manually. ACH is available for urgent payments.") Nothing
  note lg "Drawdowns at Choice were cancelled; payroll drawdowns for Column-held accounts settled normally."
run "manual_replacement" lg = do
  setClock (utc 2026 12 9 18 15)
  priya <- actor "halcyon-priya"
  ledgerline <- pure (uid ["halcyon", "cp", "ledgerline"])
  let draft = A.PaymentDraft (uid ["halcyon", "account", "operating"]) ledgerline 212_480_17 "ach" "PR-2026-12-10 payroll funding (replaces cancelled drawdown)"
  warnings <- A.precheckPayment priya draft
  note lg ("Pre-send check on Halcyon's replacement ACH: " <> T.pack (show (length warnings)) <> " warning(s). It is flagged as conditional: a risk only if Ledgerline re-requests the cancelled drawdown.")
  _ <- A.sendPayment priya draft True
  note lg "Priya Raman sends $212,480.17 to Ledgerline Payroll by ACH (simulated). Payroll is funded."
  -- About half of the other affected payroll customers do the same.
  others <- selectList [DrawdownAuthorizationOrgId !=. OrganizationKey "halcyon"] [Asc DrawdownAuthorizationOrgId]
  forM_ (zip [0 :: Int ..] others) $ \(i, Entity _ auth) -> when (even i) $ do
    let orgT = unOrganizationKey (drawdownAuthorizationOrgId auth)
    cancelled <- get (TxnKey (uid [orgT, "txn", "drawdown-pr-1210"]))
    case cancelled of
      Just t | txnStatus t == "cancelled" -> do
        admin <- actor (orgT <> "-admin")
        () <$ A.sendPayment admin (A.PaymentDraft (unAccountKey (drawdownAuthorizationAccountId auth)) (unCounterpartyKey (drawdownAuthorizationCounterpartyId auth)) (abs (txnAmountCents t)) "ach" "PR-2026-12-10 payroll (manual)") True
      _ -> pure ()
run "duplicate_request" lg = do
  setClock (utc 2026 12 9 19 30)
  priya <- actor "halcyon-priya"
  -- The guided demo invites the visitor to make this payment themselves. If they did, don't add a third.
  already <-
    count
      [ TxnOrgId ==. OrganizationKey "halcyon"
      , TxnCounterpartyId ==. Just (CounterpartyKey (uid ["halcyon", "cp", "kestrel"]))
      , TxnRail ==. "ach"
      , TxnStatus <-. ["pending", "sent"]
      ]
  if already > 0
    then note lg "Halcyon already re-sent Kestrel invoice INV-2231 by ACH (from the guided demo) while the original wire is still queued."
    else do
      _ <- A.sendPayment priya (A.PaymentDraft (uid ["halcyon", "account", "operating"]) (uid ["halcyon", "cp", "kestrel"]) 48_250_00 "ach" "INV-2231 chassis parts - resent by ACH, wire delayed") True
      note lg "Halcyon re-sends Kestrel invoice INV-2231 ($48,250.00) by ACH while the original wire is still queued at the partner bank."
  rosa <- actor "tallgrass-rosa"
  _ <- A.sendPayment rosa (A.PaymentDraft (uid ["tallgrass", "account", "operating"]) (uid ["tallgrass", "cp", "morrow"]) 4_860_00 "ach" "INV-0877 (check delayed)") True
  note lg "Tallgrass pays Morrow Print Works invoice INV-0877 by ACH while the original check is still waiting to be printed."
  -- A few background customers re-send their delayed vendor wires by ACH.
  wires <- choiceTxns ["pending"] ["domestic_wire"]
  let background = take 3 [e | e@(Entity _ t) <- wires, "gen-" `T.isPrefixOf` unOrganizationKey (txnOrgId t), txnAmountCents t < 0]
  forM_ background $ \(Entity _ t) -> do
    let orgT = unOrganizationKey (txnOrgId t)
    admin <- actor (orgT <> "-admin")
    forM_ (txnCounterpartyId t) $ \c ->
      A.sendPayment admin (A.PaymentDraft (unAccountKey (txnAccountId t)) (unCounterpartyKey c) (abs (txnAmountCents t)) "ach" (maybe "" id (txnExternalMemo t))) True
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 10 1 0)
  A.publishUpdate jordan incidentId "identified"
    "Outgoing domestic wires are being processed manually, first in, first out. International wires are expected to resume tomorrow morning."
    (Just "If your payment is delayed, please don't send a duplicate, even by ACH. The original payment may still go through.") Nothing
  note lg "Mercury now asks customers not to send duplicates. Continuity had already flagged both duplicates for review."
run "partial_restoration" lg = do
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 11 0 55)
  A.publishUpdate jordan incidentId "identified"
    "Outgoing international wires have been fixed and are back to normal. Incoming wires are processing."
    Nothing (Just ["international_wire"])
  settleDueAch lg
  intl <- choiceTxns ["pending"] ["international_wire"]
  forM_ intl $ \(Entity (TxnKey tid) t) -> do
    r <- A.settleTxn tid
    when (unOrganizationKey (txnOrgId t) == "fernway") (logEvent lg "Fernway's international wire to Brightway settles (status -> sent)" r)
  -- Incoming capital-call wire: deliver v3 before v2, then re-deliver v3.
  let lp = uid ["marrow", "txn", "lp-call-4"]
  now <- getNow
  let v2 = A.updateEvent lp 2 (utc 2026 12 11 0 40) [("bankDescription", "WIRE IN ASHGROVE FAMILY OFFICE CAPITAL CALL 4 (MANUAL)")]
      v3 = A.updateEvent lp 3 now [("status", "sent"), ("postedAt", toJSON now)]
  logEvent lg "Out of order: v3 (status -> sent) for Marrow & Pine's incoming wire arrives first" =<< A.deliver v3
  logEvent lg "Late: v2 (bankDescription) arrives after v3 and still applies its field" =<< A.deliver v2
  logEvent lg "Re-delivery: v3 arrives again (at-least-once delivery)" =<< A.deliver v3
  -- Manual FIFO processing clears the oldest background domestic wires.
  domestic <- choiceTxns ["pending"] ["domestic_wire"]
  let fifo = take 4 [e | e@(Entity _ t) <- domestic, "gen-" `T.isPrefixOf` unOrganizationKey (txnOrgId t)]
  forM_ fifo $ \(Entity (TxnKey tid) _) -> A.settleTxn tid
  note lg (T.pack (show (length fifo)) <> " of the oldest queued domestic wires were processed manually (first in, first out).")
  setClock (utc 2026 12 11 16 0)
  A.publishUpdate jordan incidentId "identified"
    "Any drawdown request that reaches Choice during the disruption will be rejected, and your payroll or other provider may not receive a rejection notice."
    (Just "Pay your provider directly (ACH if possible) and ask them not to request the drawdown, or remove your wire drawdown authorization or lower its limit to $0.01. You'll need to restore it before your next payroll.") Nothing
  priya <- actor "halcyon-priya"
  A.setAuthorizationLimit priya (uid ["halcyon", "auth", "ledgerline"]) 1
  note lg "Priya lowers Ledgerline's drawdown limit to $0.01 as advised. Continuity schedules a reminder to restore it before the Dec 24 payroll."
  setClock (utc 2026 12 11 20 1)
  A.publishUpdate jordan incidentId "monitoring"
    "New ACH, wire and check payments can be initiated. Internal and Treasury transfers may be delayed a couple of hours. Wire drawdowns remain unavailable."
    Nothing (Just ["international_wire", "internal"])
run "full_restoration" lg = do
  jordan <- actor "ops-jordan"
  setClock (utc 2026 12 14 15 42)
  settleDueAch lg
  backlog <- choiceTxns ["pending"] disruptedRails
  results <- forM backlog $ \(Entity (TxnKey tid) t) -> do
    r <- A.settleTxn tid
    pure (if unOrganizationKey (txnOrgId t) `elem` ["halcyon", "tallgrass"] then Just (txnCounterpartyName t, r) else Nothing)
  forM_ (catMaybes results) $ \(name, r) -> logEvent lg ("Queued payment to " <> name <> " processes (status -> sent)") r
  note lg (T.pack (show (length backlog)) <> " queued payments processed across all affected customers.")
  A.resolveIncident jordan incidentId
    "Wire drawdowns have resumed. Drawdowns submitted after 7 PM ET on Friday, December 11 will process; earlier ones will remain cancelled."
    (Just "If you already paid your provider another way, make sure they do not initiate a drawdown for the same payment. Restore any drawdown authorization you removed or lowered.")
  note lg "Incident resolved. Recovery work continues per customer."
run "customer_recovery" lg = do
  setClock (utc 2026 12 15 15 0)
  priya <- actor "halcyon-priya"
  let org = OrganizationKey "halcyon"
  cases <- selectList [DuplicateCaseOrgId ==. org, DuplicateCaseStatus ==. "open"] [Asc DuplicateCaseId]
  forM_ cases $ \(Entity (DuplicateCaseKey cid) c) ->
    if duplicateCaseConditional c
      then do
        A.decideDuplicate priya cid "dismissed" (Just "Ledgerline confirmed they will not re-request the cancelled Dec 9 drawdown.")
        note lg "Dismissed the payroll match after Ledgerline confirmed in writing it won't re-request the drawdown."
      else do
        A.decideDuplicate priya cid "confirmed" (Just "Same invoice paid by wire and by ACH.")
        note lg "Confirmed the Kestrel match: invoice INV-2231 was paid by both wire and ACH."
  A.setAuthorizationLimit priya (uid ["halcyon", "auth", "ledgerline"]) 300_000_00
  note lg "Restored Ledgerline's drawdown limit to $300,000.00 ahead of the Dec 24 payroll."
  tasks <- selectList [RecoveryTaskOrgId ==. org, RecoveryTaskStatus ==. "open", RecoveryTaskOwner ==. "customer"] [Asc RecoveryTaskPriority]
  forM_ (sortOn (recoveryTaskPriority . entityVal) tasks) $ \(Entity (RecoveryTaskKey tid) t) -> do
    A.completeTask priya tid (Just "Completed during demo recovery.")
    note lg ("Done: " <> recoveryTaskTitle t)
  remaining <- count [RecoveryTaskOrgId ==. org, RecoveryTaskStatus ==. "open"]
  note lg (if remaining == 0 then "Halcyon has no outstanding recovery steps." else T.pack (show remaining) <> " step(s) remain with Mercury operations.")
run other _ = badRequest ("Unknown step " <> other)
