-- | State-changing operations. HTTP handlers and the simulator both call these,
-- so validation, permissions, audit logging and recomputation are identical
-- whether a person clicks a button or the demo script advances.
--
-- Everything runs inside the caller's database transaction. Simulated money
-- movement is expressed as Mercury-format events delivered through the real
-- ingestion path ('deliver'); nothing here ever calls Mercury.
module Continuity.Actions
  ( -- * Actors
    Actor
  , isOps
    -- * Simulated Mercury events
  , webhookSecret
  , deliver
  , createEvent
  , updateEvent
  , settleTxn
  , cancelTxn
  , NewTxn (..)
    -- * Customer
  , PaymentDraft (..)
  , precheckPayment
  , sendPayment
  , decideDuplicate
  , completeTask
  , setAuthorizationLimit
    -- * Operations
  , IncidentDraft (..)
  , previewIncident
  , createIncident
  , publishUpdate
  , resolveIncident
  , opsCancelTransaction
  , opsCompleteTask
  , rails
  ) where

import Continuity.App
import Continuity.Audit qualified as Audit
import Continuity.Domain.Duplicates qualified as D
import Continuity.Domain.Impact qualified as I
import Continuity.Domain.Recovery qualified as R
import Continuity.Events qualified as Ev
import Continuity.Json
import Continuity.Model
import Continuity.Money
import Continuity.Services
import Control.Monad (forM_, unless, when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as A
import Data.Aeson.Key qualified as K
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Text.Encoding (encodeUtf8)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, addUTCTime, nominalDay)
import Data.Time.Clock.POSIX (getPOSIXTime)
import Data.UUID qualified as UUID
import Data.UUID.V5 qualified as V5
import Database.Persist
import System.IO.Unsafe (unsafePerformIO)
import System.Environment (lookupEnv)

type Actor = Entity AppUser

isOps :: Actor -> Bool
isOps (Entity _ u) = appUserRole u `elem` ["ops_agent", "ops_lead"]

actorId :: Actor -> Text
actorId = unAppUserKey . entityKey

role :: Actor -> Text
role = appUserRole . entityVal

-- | Customers may only touch their own org. Ops may touch any.
requireOrg :: Actor -> OrganizationId -> DB ()
requireOrg a org
  | isOps a = pure ()
  | appUserOrgId (entityVal a) == Just org = pure ()
  | otherwise = notFound "Not found."

requireOps :: Bool -> Actor -> DB ()
requireOps lead a = do
  unless (isOps a) (forbidden "Internal operations only.")
  when (lead && role a /= "ops_lead") (forbidden "Only an incident lead can do this.")

rails :: [Text]
rails = ["ach", "domestic_wire", "international_wire", "wire_drawdown", "check", "internal"]

-- Simulated Mercury events -----------------------------------------------------

{-# NOINLINE webhookSecret #-}
webhookSecret :: Text
webhookSecret = unsafePerformIO (maybe "local-simulation-secret" T.pack <$> lookupEnv "CONTINUITY_WEBHOOK_SECRET")

eventNs :: UUID.UUID
eventNs = fromMaybe UUID.nil (UUID.fromText "0b8e4d7e-8d0c-4a0e-bb5f-1d7c2a4c9e31")

-- | Deterministic RFC 4122 v5 id: the same simulated fact always gets the same
-- event id, so replaying a step is recognised as a duplicate delivery.
uuid5 :: Text -> Text
uuid5 = UUID.toText . V5.generateNamed eventNs . BS.unpack . encodeUtf8

iso :: UTCTime -> Value
iso = A.toJSON

-- | Sign and deliver one Mercury-format event through the real ingestion path.
deliver :: Value -> DB Ev.IngestResult
deliver ev = do
  let body = BL.toStrict (A.encode ev)
  ts <- liftIO (floor <$> getPOSIXTime)
  Ev.ingest webhookSecret True body (Just (Ev.sign webhookSecret ts body))

data NewTxn = NewTxn
  { ntId :: Text
  , ntAccount :: Text
  , ntCounterpartyId :: Maybe Text
  , ntCounterpartyName :: Text
  , ntAmount :: Cents -- ^ signed
  , ntKind :: Text
  , ntRail :: Text
  , ntCreatedAt :: UTCTime
  , ntEta :: UTCTime
  , ntMemo :: Text
  }

createEvent :: NewTxn -> Value
createEvent NewTxn {..} =
  object
    [ "id" .= uuid5 (ntId <> ":1")
    , "resourceType" .= ("transaction" :: Text)
    , "resourceId" .= ntId
    , "operationType" .= ("create" :: Text)
    , "resourceVersion" .= (1 :: Int)
    , "occurredAt" .= iso ntCreatedAt
    , "changedPaths" .= ([] :: [Text])
    , "previousValues" .= Null
    , "mergePatch"
        .= object
          [ "id" .= ntId
          , "accountId" .= ntAccount
          , "amount" .= Number (centsToScientific ntAmount)
          , "counterpartyId" .= ntCounterpartyId
          , "counterpartyName" .= ntCounterpartyName
          , "kind" .= ntKind
          , "status" .= ("pending" :: Text)
          , "createdAt" .= iso ntCreatedAt
          , "estimatedDeliveryDate" .= iso ntEta
          , "postedAt" .= Null
          , "failedAt" .= Null
          , "externalMemo" .= ntMemo
          , "bankDescription" .= ntMemo
          , "details" .= details
          , "dashboardLink" .= ("https://example.invalid/transactions/" <> ntId)
          ]
    ]
  where
    masked = object ["accountNumber" .= ("••••" :: Text), "routingNumber" .= ("••••" :: Text)]
    details = object $ case ntRail of
      "domestic_wire" -> ["domesticWireRoutingInfo" .= masked]
      "international_wire" -> ["internationalWireRoutingInfo" .= object ["iban" .= ("••••" :: Text)]]
      "ach" -> ["electronicRoutingInfo" .= masked]
      "check" -> ["address" .= object ["address1" .= ("•••" :: Text)]]
      _ -> []

-- | An update event at an explicit or next version. @patch@ uses Mercury field names.
updateEvent :: Text -> Int -> UTCTime -> [(Text, Value)] -> Value
updateEvent tid version at patch =
  object
    [ "id" .= uuid5 (tid <> ":" <> T.pack (show version))
    , "resourceType" .= ("transaction" :: Text)
    , "resourceId" .= tid
    , "operationType" .= ("update" :: Text)
    , "resourceVersion" .= version
    , "occurredAt" .= iso at
    , "changedPaths" .= map fst patch
    , "mergePatch" .= object [K.fromText k .= v | (k, v) <- patch]
    , "previousValues" .= object []
    ]

nextVersion :: Text -> DB Int
nextVersion tid = maybe 1 ((+ 1) . txnResourceVersion) <$> get (TxnKey tid)

settleTxn :: Text -> DB Ev.IngestResult
settleTxn tid = do
  now <- getNow
  v <- nextVersion tid
  deliver (updateEvent tid v now [("status", "sent"), ("postedAt", iso now)])

cancelTxn :: Text -> Text -> DB Ev.IngestResult
cancelTxn tid reason = do
  now <- getNow
  v <- nextVersion tid
  deliver (updateEvent tid v now [("status", "cancelled"), ("failedAt", iso now), ("reasonForFailure", String reason)])

-- Customer: payments -------------------------------------------------------------

data PaymentDraft = PaymentDraft
  { pdAccountId :: Text
  , pdCounterpartyId :: Text
  , pdAmount :: Cents -- ^ positive
  , pdRail :: Text
  , pdMemo :: Text
  }

validateDraft :: Actor -> PaymentDraft -> DB (Entity Account, Entity Counterparty)
validateDraft a d = do
  when (role a /= "admin") (forbidden "Only admins can send payments.")
  macct <- getEntity (AccountKey (pdAccountId d))
  mcp <- getEntity (CounterpartyKey (pdCounterpartyId d))
  case (macct, mcp) of
    (Just acct, Just cp)
      | Just (accountOrgId (entityVal acct)) == appUserOrgId (entityVal a)
      , counterpartyOrgId (entityVal cp) == accountOrgId (entityVal acct) -> do
          when (pdAmount d <= 0) (badRequest "Amount must be positive.")
          when (pdAmount d > 10_000_000_00) (badRequest "Amount exceeds the simulated per-payment limit of $10,000,000.00.")
          unless (pdRail d `elem` ["ach", "domestic_wire", "international_wire", "check"]) (badRequest "Unsupported payment method.")
          pure (acct, cp)
    _ -> notFound "Not found."

-- | Run duplicate detection on a payment /before/ it is sent.
precheckPayment :: Actor -> PaymentDraft -> DB [Value]
precheckPayment a d = do
  (Entity _ acct, Entity (CounterpartyKey cpId) cp) <- validateDraft a d
  now <- getNow
  let org = accountOrgId acct
  affected <- Set.fromList . map (unTxnKey . incidentImpactTxnId . entityVal) <$> selectList [IncidentImpactOrgId ==. org] []
  cps <- selectList [CounterpartyOrgId ==. org] []
  let fps = Map.fromList [(unCounterpartyKey k, counterpartyDestinationFingerprint c) | Entity k c <- cps]
  recent <- selectList [TxnOrgId ==. org, TxnAmountCents <. 0, TxnCreatedAt >=. addUTCTime (negate (realToFrac duplicateLookbackDays) * nominalDay) now] []
  let candidate =
        D.PaymentFacts
          { D.pfId = "__draft__"
          , D.pfAmount = pdAmount d
          , D.pfCounterpartyId = Just cpId
          , D.pfCounterpartyName = counterpartyName cp
          , D.pfDestination = counterpartyDestinationFingerprint cp
          , D.pfRail = fromMaybe D.Ach (D.parseRail (pdRail d))
          , D.pfStatus = "pending"
          , D.pfCreatedAt = now
          , D.pfReference = pdMemo d
          , D.pfObligationId = Nothing
          , D.pfIncidentAffected = False
          }
      warnings =
        [ (D.score m, warningJson e m)
        | e <- recent
        , Just f <- [paymentFacts fps affected e]
        , Just m <- [D.evaluatePair D.defaultConfig [] candidate f]
        ]
  pure (map snd (sortOn (Down . fst) warnings))
  where
    warningJson (Entity (TxnKey tid) t) m =
      object
        [ "transactionId" .= tid
        , "score" .= D.score m
        , "confidence" .= D.confidence m
        , "summary" .= D.riskSummary m
        , "reasons" .= D.reasons m
        , "counterEvidence" .= D.counterEvidence m
        , "conditional" .= D.conditional m
        , "existing"
            .= object
              [ "status" .= txnStatus t
              , "rail" .= txnRail t
              , "amountCents" .= txnAmountCents t
              , "createdAt" .= txnCreatedAt t
              , "memo" .= txnExternalMemo t
              ]
        ]

-- | Create a /simulated/ outgoing payment. Requires explicit acknowledgement
-- when the pre-send check finds a possible duplicate.
sendPayment :: Actor -> PaymentDraft -> Bool -> DB Text
sendPayment a d acknowledged = do
  (Entity (AccountKey acctId) acct, Entity (CounterpartyKey cpId) cp) <- validateDraft a d
  sizeLimit "payments" 2000 =<< count ([] :: [Filter Txn])
  warnings <- precheckPayment a d
  when (not (null warnings) && not acknowledged) $
    conflict "Possible duplicate payment. Review the warning and confirm to proceed."
  now <- getNow
  let org = accountOrgId acct
      tid = uuid5 ("payment:" <> unOrganizationKey org <> ":" <> cpId <> ":" <> T.pack (show (unCents (pdAmount d))) <> ":" <> T.pack (show now))
      eta = case pdRail d of
        "ach" -> addUTCTime (20 * 3600) now
        "check" -> addUTCTime (4 * nominalDay) now
        _ -> addUTCTime (6 * 3600) now
  _ <-
    deliver . createEvent $
      NewTxn
        { ntId = tid
        , ntAccount = acctId
        , ntCounterpartyId = Just cpId
        , ntCounterpartyName = counterpartyName cp
        , ntAmount = negate (pdAmount d)
        , ntKind = if pdRail d == "ach" then "externalTransfer" else "outgoingPayment"
        , ntRail = pdRail d
        , ntCreatedAt = now
        , ntEta = eta
        , ntMemo = pdMemo d
        }
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey org)) "payment.initiated" "transaction" tid
      ( formatUsd (pdAmount d) <> " " <> pdRail d <> " to " <> counterpartyName cp
          <> if null warnings then "" else " (duplicate warning acknowledged)"
      ))
      {Audit.eAfter = Just (object ["duplicateWarnings" .= length warnings])}
  recomputeOrg org
  pure tid

-- Customer: decisions ---------------------------------------------------------------

decideDuplicate :: Actor -> Text -> Text -> Maybe Text -> DB ()
decideDuplicate a caseId decision note = do
  Entity k c <- maybe (notFound "Not found.") pure =<< getEntity (DuplicateCaseKey caseId)
  requireOrg a (duplicateCaseOrgId c)
  when (isOps a || role a /= "admin") (forbidden "Only the business's admins can confirm or dismiss a possible duplicate.")
  unless (decision `elem` ["confirmed", "dismissed"]) (badRequest "Decision must be 'confirmed' or 'dismissed'.")
  unless (duplicateCaseStatus c `elem` ["open", "confirmed", "dismissed"]) (conflict ("Case is already " <> duplicateCaseStatus c <> "."))
  let cleanNote = T.strip <$> note
  when (decision == "dismissed" && maybe True T.null cleanNote) (badRequest "Add a short note explaining why both payments are intended.")
  now <- getNow
  update k [DuplicateCaseStatus =. decision, DuplicateCaseDecisionNote =. cleanNote, DuplicateCaseDecidedBy =. Just (actorId a), DuplicateCaseDecidedAt =. Just now]
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey (duplicateCaseOrgId c))) ("duplicate." <> decision) "duplicate_case" caseId
      (T.toTitle decision <> ": " <> duplicateCaseRiskSummary c <> maybe "" (" Note: " <>) cleanNote))
      { Audit.eBefore = Just (object ["status" .= duplicateCaseStatus c])
      , Audit.eAfter = Just (object ["status" .= decision])
      }
  recomputeOrg (duplicateCaseOrgId c)

-- | Bound how much one demo world can grow. Generous for real use of the demo;
-- a reset restores the starting state.
sizeLimit :: Text -> Int -> Int -> DB ()
sizeLimit what limit n =
  when (n >= limit) $
    throwApp 429 ("This demo has reached its limit of " <> T.pack (show limit) <> " " <> what <> ". Reset the simulation to start over.")

-- | Tasks backed by a recorded decision complete through that decision instead.
decisionBacked :: Text -> Maybe Text
decisionBacked = \case
  "review_duplicate" -> Just "Confirm or dismiss the possible duplicate to complete this step."
  "restore_authorization" -> Just "Restore the drawdown limit to complete this step."
  "cancel_duplicate" -> Just "Cancel the queued payment to complete this step."
  _ -> Nothing

completeTask :: Actor -> Text -> Maybe Text -> DB ()
completeTask a taskId note = do
  Entity k t <- maybe (notFound "Not found.") pure =<< getEntity (RecoveryTaskKey taskId)
  requireOrg a (recoveryTaskOrgId t)
  when (isOps a) (forbidden "Customer steps are completed by the customer.")
  when (recoveryTaskOwner t == "mercury") (forbidden "This step is Mercury's responsibility.")
  when (recoveryTaskOwnerRole t == "admin" && role a /= "admin") (forbidden "This step needs an admin.")
  forM_ (decisionBacked (recoveryTaskKind t)) (conflict)
  when (recoveryTaskStatus t /= "open") (conflict ("Task is already " <> recoveryTaskStatus t <> "."))
  now <- getNow
  update k [RecoveryTaskStatus =. "done", RecoveryTaskCompletedBy =. Just (actorId a), RecoveryTaskCompletedAt =. Just now]
  when (recoveryTaskKind t == "request_refund") $
    forM_ (recoveryTaskDuplicateCaseId t) $ \ck ->
      update ck [DuplicateCaseStatus =. "resolved", DuplicateCaseDecisionNote =. Just "Paid twice; refund requested from the recipient."]
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey (recoveryTaskOrgId t))) "task.completed" "recovery_task" taskId
      (recoveryTaskTitle t <> maybe "" (". Note: " <>) note))
      { Audit.eBefore = Just (object ["status" .= ("open" :: Text)])
      , Audit.eAfter = Just (object ["status" .= ("done" :: Text)])
      }
  recomputeOrg (recoveryTaskOrgId t)

setAuthorizationLimit :: Actor -> Text -> Cents -> DB ()
setAuthorizationLimit a authId limit = do
  Entity k auth <- maybe (notFound "Not found.") pure =<< getEntity (DrawdownAuthorizationKey authId)
  requireOrg a (drawdownAuthorizationOrgId auth)
  when (isOps a || role a /= "admin") (forbidden "Only the business's admins can change drawdown authorizations.")
  when (limit < 1 || limit > 50_000_000_00) (badRequest "Limit must be between $0.01 and $50,000,000.00.")
  now <- getNow
  cp <- get (drawdownAuthorizationCounterpartyId auth)
  update k [DrawdownAuthorizationLimitCents =. limit, DrawdownAuthorizationUpdatedAt =. now]
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey (drawdownAuthorizationOrgId auth))) "authorization.limit_changed" "drawdown_authorization" authId
      ( maybe "Provider" counterpartyName cp <> " drawdown limit " <> formatUsd (drawdownAuthorizationLimitCents auth)
          <> " -> " <> formatUsd limit
      ))
      { Audit.eBefore = Just (object ["limitCents" .= drawdownAuthorizationLimitCents auth])
      , Audit.eAfter = Just (object ["limitCents" .= limit])
      }
  -- Restoring the limit completes the reminder; credit the person who did it.
  when (limit >= drawdownAuthorizationOriginalLimitCents auth) $
    updateWhere
      [RecoveryTaskOrgId ==. drawdownAuthorizationOrgId auth, RecoveryTaskDedupeKey ==. ("restore_authorization:" <> authId), RecoveryTaskStatus ==. "open"]
      [RecoveryTaskStatus =. "done", RecoveryTaskCompletedBy =. Just (actorId a), RecoveryTaskCompletedAt =. Just now]
  recomputeOrg (drawdownAuthorizationOrgId auth)

-- Operations ------------------------------------------------------------------

data IncidentDraft = IncidentDraft
  { idTitle :: Text
  , idSummary :: Text
  , idSeverity :: Text
  , idBanks :: [Text]
  , idRails :: [Text]
  , idDirections :: [Text]
  , idWindowStart :: UTCTime
  , idWindowEnd :: Maybe UTCTime
  }

validateIncident :: IncidentDraft -> DB ()
validateIncident d = do
  when (T.null (T.strip (idTitle d))) (badRequest "Title is required.")
  unless (idSeverity d `elem` ["minor", "major", "critical"]) (badRequest "Severity must be minor, major or critical.")
  banks <- selectKeysList [] [] :: DB [PartnerBankId]
  when (null (idBanks d) || any (\b -> PartnerBankKey b `notElem` banks) (idBanks d)) (badRequest "Select at least one valid partner bank.")
  when (null (idRails d) || any (`notElem` rails) (idRails d)) (badRequest "Select at least one valid payment method.")
  when (null (idDirections d) || any (`notElem` ["incoming", "outgoing"]) (idDirections d)) (badRequest "Select at least one direction.")
  forM_ (idWindowEnd d) $ \e -> when (e <= idWindowStart d) (badRequest "Window end must be after window start.")

draftScope :: IncidentDraft -> I.Scope
draftScope d = I.Scope (idBanks d) (idRails d) [] (idDirections d) (idWindowStart d) (idWindowEnd d)

previewIncident :: Actor -> IncidentDraft -> DB Value
previewIncident a d = do
  requireOps False a
  validateIncident d
  now <- getNow
  rows <- classifyScope (draftScope d) now Nothing
  orgNames <- Map.fromList . map (\(Entity k o) -> (k, organizationName o)) <$> selectList [] []
  let byOrg = Map.fromListWith (\(c1, a1) (c2, a2) -> (c1 + c2, a1 + a2)) [(txnOrgId t, (1 :: Int, abs (txnAmountCents t))) | (Entity _ t, _) <- rows]
      count k = length [() | (_, r) <- rows, I.impactText (I.irImpact r) == k]
  pure $
    object
      [ "businesses" .= Map.size byOrg
      , "transactions" .= length rows
      , "amountCents" .= sum [abs (txnAmountCents t) | (Entity _ t, _) <- rows]
      , "byImpact" .= object [K.fromText k .= count k | k <- ["cancelled", "delayed", "at_risk", "completed_late"]]
      , "byOrg"
          .= [ object ["orgId" .= unOrganizationKey o, "name" .= Map.findWithDefault "" o orgNames, "transactions" .= c, "amountCents" .= amt]
             | (o, (c, amt)) <- sortOn (\(_, (_, amt)) -> Down amt) (Map.toList byOrg)
             ]
      ]

createIncident :: Actor -> IncidentDraft -> Text -> Maybe Text -> DB Text
createIncident a d firstUpdate fixedId = do
  requireOps True a
  validateIncident d
  sizeLimit "incidents" 25 =<< count ([] :: [Filter Incident])
  when (T.null (T.strip firstUpdate)) (badRequest "The first customer-facing update is required.")
  now <- getNow
  let iid = fromMaybe (uuid5 ("incident:" <> idTitle d <> T.pack (show now))) fixedId
  insertKey
    (IncidentKey iid)
    Incident
      { incidentTitle = T.strip (idTitle d)
      , incidentSummary = T.strip (idSummary d)
      , incidentStatus = "investigating"
      , incidentSeverity = idSeverity d
      , incidentPartnerBankIds = JSONB (idBanks d)
      , incidentRails = JSONB (idRails d)
      , incidentRestoredRails = JSONB []
      , incidentDirections = JSONB (idDirections d)
      , incidentWindowStart = idWindowStart d
      , incidentWindowEnd = idWindowEnd d
      , incidentResolvedAt = Nothing
      , incidentCreatedBy = Just (actorId a)
      , incidentCreatedAt = now
      , incidentSourceNote = Nothing
      }
  insert_ (IncidentUpdate (IncidentKey iid) "investigating" (T.strip firstUpdate) Nothing now (Just (actorId a)))
  Audit.record
    (Audit.entry (actorId a) "user" Nothing "incident.published" "incident" iid ("Published: " <> idTitle d))
      {Audit.eAfter = Just (object ["partnerBankIds" .= idBanks d, "rails" .= idRails d, "severity" .= idSeverity d])}
  recomputeAll
  pure iid

publishUpdate :: Actor -> Text -> Text -> Text -> Maybe Text -> Maybe [Text] -> DB ()
publishUpdate a iid status body action restored = do
  requireOps True a
  inc <- maybe (notFound "Not found.") pure =<< get (IncidentKey iid)
  when (incidentStatus inc == "resolved") (conflict "Incident is resolved.")
  sizeLimit "incident updates" 300 =<< count ([] :: [Filter IncidentUpdate])
  unless (status `elem` ["investigating", "identified", "monitoring"]) (badRequest "Use resolve to close an incident.")
  when (T.null (T.strip body)) (badRequest "Update text is required.")
  forM_ restored $ \rs -> when (any (`notElem` unJSONB (incidentRails inc)) rs) (badRequest "Restored payment methods must be within the incident's scope.")
  now <- getNow
  let restored' = maybe (unJSONB (incidentRestoredRails inc)) (Set.toList . Set.fromList) restored
  update (IncidentKey iid) [IncidentStatus =. status, IncidentRestoredRails =. JSONB restored']
  insert_ (IncidentUpdate (IncidentKey iid) status (T.strip body) action now (Just (actorId a)))
  Audit.record
    (Audit.entry (actorId a) "user" Nothing "incident.updated" "incident" iid (T.toTitle status <> ": " <> T.take 140 (T.strip body)))
      { Audit.eBefore = Just (object ["status" .= incidentStatus inc, "restoredRails" .= unJSONB (incidentRestoredRails inc)])
      , Audit.eAfter = Just (object ["status" .= status, "restoredRails" .= restored'])
      }
  recomputeAll

resolveIncident :: Actor -> Text -> Text -> Maybe Text -> DB ()
resolveIncident a iid body action = do
  requireOps True a
  inc <- maybe (notFound "Not found.") pure =<< get (IncidentKey iid)
  when (incidentStatus inc == "resolved") (conflict "Incident is already resolved.")
  when (T.null (T.strip body)) (badRequest "A resolution update is required.")
  now <- getNow
  update
    (IncidentKey iid)
    [ IncidentStatus =. "resolved"
    , IncidentResolvedAt =. Just now
    , IncidentWindowEnd =. Just (fromMaybe now (incidentWindowEnd inc))
    , IncidentRestoredRails =. incidentRails inc
    ]
  insert_ (IncidentUpdate (IncidentKey iid) "resolved" (T.strip body) action now (Just (actorId a)))
  Audit.record
    (Audit.entry (actorId a) "user" Nothing "incident.resolved" "incident" iid ("Resolved: " <> incidentTitle inc))
      {Audit.eBefore = Just (object ["status" .= incidentStatus inc]), Audit.eAfter = Just (object ["status" .= ("resolved" :: Text)])}
  recomputeAll

-- | Simulated: an operator cancels a payment still queued at the partner bank
-- because the customer confirmed it as a duplicate. Refused otherwise.
opsCancelTransaction :: Actor -> Text -> Text -> DB ()
opsCancelTransaction a tid reason = do
  requireOps False a
  t <- maybe (notFound "Not found.") pure =<< get (TxnKey tid)
  when (txnStatus t /= "pending") (conflict ("Only pending payments can be cancelled (this one is " <> txnStatus t <> ")."))
  when (T.null (T.strip reason)) (badRequest "A reason is required.")
  confirmed <-
    selectFirst
      ([DuplicateCaseOrgId ==. txnOrgId t, DuplicateCaseStatus ==. "confirmed", DuplicateCaseTxnAId ==. TxnKey tid]
        ||. [DuplicateCaseOrgId ==. txnOrgId t, DuplicateCaseStatus ==. "confirmed", DuplicateCaseTxnBId ==. TxnKey tid])
      []
  Entity (DuplicateCaseKey caseId) c <- maybe (conflict "Cancellation requires a customer-confirmed duplicate on this payment.") pure confirmed
  -- Same rule the recovery checklist uses: never the customer's legitimate replacement.
  let otherId = if unTxnKey (duplicateCaseTxnAId c) == tid then unTxnKey (duplicateCaseTxnBId c) else unTxnKey (duplicateCaseTxnAId c)
  other <- maybe (notFound "Not found.") pure =<< get (TxnKey otherId)
  case R.cancellationTarget (duplicateCaseConditional c) (txnView tid t) (txnView otherId other) of
    Just target | R.tvId target == tid -> pure ()
    _ | duplicateCaseConditional c -> conflict "This payment is the customer's replacement for a payment that was already cancelled. It must not be stopped."
      | otherwise -> conflict "Stop the other payment in this pair: only the original queued payment is cancelled."
  r <- cancelTxn tid (T.strip reason)
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey (txnOrgId t))) "transaction.cancelled_by_ops" "transaction" tid
      ("Cancelled queued " <> formatUsd (abs (txnAmountCents t)) <> " to " <> txnCounterpartyName t <> ": " <> T.strip reason))
      { Audit.eBefore = Just (object ["status" .= ("pending" :: Text)])
      , Audit.eAfter = Just (object ["status" .= ("cancelled" :: Text), "eventOutcome" .= Ev.irOutcome r])
      }
  -- This cancellation is what the checklist step asked for: credit it to the operator, rather
  -- than letting recompute retire it as "no longer needed".
  now <- getNow
  updateWhere
    [RecoveryTaskOrgId ==. txnOrgId t, RecoveryTaskDedupeKey ==. ("cancel_duplicate:" <> caseId), RecoveryTaskStatus ==. "open"]
    [RecoveryTaskStatus =. "done", RecoveryTaskCompletedBy =. Just (actorId a), RecoveryTaskCompletedAt =. Just now]
  recomputeOrg (txnOrgId t)

opsCompleteTask :: Actor -> Text -> Maybe Text -> DB ()
opsCompleteTask a taskId note = do
  requireOps False a
  Entity k t <- maybe (notFound "Not found.") pure =<< getEntity (RecoveryTaskKey taskId)
  when (recoveryTaskOwner t /= "mercury") (forbidden "Customer steps are completed by the customer.")
  forM_ (decisionBacked (recoveryTaskKind t)) conflict
  when (recoveryTaskStatus t /= "open") (conflict ("Task is already " <> recoveryTaskStatus t <> "."))
  now <- getNow
  update k [RecoveryTaskStatus =. "done", RecoveryTaskCompletedBy =. Just (actorId a), RecoveryTaskCompletedAt =. Just now]
  Audit.record
    (Audit.entry (actorId a) "user" (Just (unOrganizationKey (recoveryTaskOrgId t))) "task.completed" "recovery_task" taskId
      (recoveryTaskTitle t <> maybe "" (". Note: " <>) note))
