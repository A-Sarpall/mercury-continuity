-- | Read models. Every customer view takes the org from the authenticated
-- actor, never from the request. All money math happens here or in the
-- domain modules; the frontend only formats what it receives.
module Continuity.Views
  ( me
  , personas
  , customerOverview
  , customerIncidents
  , customerTransactions
  , TxnFilter (..)
  , customerTransaction
  , customerDuplicates
  , customerRecovery
  , customerPayees
  , opsDashboard
  , opsIncidents
  , opsCustomers
  , opsCustomer
  , opsTasks
  , opsAudit
  , opsEvents
  , simulationView
  ) where

import Continuity.Actions (Actor, isOps)
import Continuity.App
import Continuity.Domain.Recovery (railName)
import Continuity.Domain.Recovery qualified as R
import Continuity.Services (txnView)
import Continuity.Json
import Continuity.Model
import Continuity.Money
import Continuity.Simulation.Scenario qualified as S
import Data.Aeson (Value (..), object, toJSON, (.=))
import Data.Aeson.Key qualified as K
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, addUTCTime, nominalDay)
import Database.Persist

-- Helpers ----------------------------------------------------------------------

orgOf :: Actor -> DB OrganizationId
orgOf a = case appUserOrgId (entityVal a) of
  Just o | not (isOps a) -> pure o
  _ -> forbidden "Customer view requires a customer user."

requireOpsView :: Actor -> DB ()
requireOpsView a = if isOps a then pure () else forbidden "Internal operations only."

data Ctx = Ctx
  { cAccounts :: Map AccountId Account
  , cBanks :: Map PartnerBankId Text
  , cImpacts :: Map TxnId [IncidentImpact]
  , cDuplicates :: Map TxnId [Text]
  , cObligations :: Map ObligationId Obligation
  }

loadCtx :: Maybe OrganizationId -> DB Ctx
loadCtx morg = do
  accounts <- maybe (selectList [] []) (\o -> selectList [AccountOrgId ==. o] []) morg
  banks <- selectList [] []
  impacts <- maybe (selectList [] []) (\o -> selectList [IncidentImpactOrgId ==. o] []) morg
  cases <- maybe (selectList [] []) (\o -> selectList [DuplicateCaseOrgId ==. o] []) morg
  obls <- maybe (selectList [] []) (\o -> selectList [ObligationOrgId ==. o] []) morg
  pure
    Ctx
      { cAccounts = Map.fromList [(k, v) | Entity k v <- accounts]
      , cBanks = Map.fromList [(k, partnerBankName v) | Entity k v <- banks]
      , cImpacts = Map.fromListWith (++) [(incidentImpactTxnId i, [i]) | Entity _ i <- impacts]
      , cDuplicates =
          Map.fromListWith
            (++)
            ( concat
                [ [(duplicateCaseTxnAId c, [cid]), (duplicateCaseTxnBId c, [cid])]
                | Entity (DuplicateCaseKey cid) c <- cases
                , duplicateCaseStatus c `elem` ["open", "confirmed"]
                ]
            )
      , cObligations = Map.fromList [(k, v) | Entity k v <- obls]
      }

txnJson :: Ctx -> Entity Txn -> Value
txnJson ctx (Entity k@(TxnKey tid) t) =
  object
    [ "id" .= tid
    , "accountId" .= unAccountKey (txnAccountId t)
    , "accountName" .= fmap accountName acct
    , "accountLast4" .= fmap accountLast4 acct
    , "partnerBank" .= (acct >>= \a -> Map.lookup (accountPartnerBankId a) (cBanks ctx))
    , "partnerBankId" .= fmap (unPartnerBankKey . accountPartnerBankId) acct
    , "counterpartyId" .= fmap unCounterpartyKey (txnCounterpartyId t)
    , "counterpartyName" .= txnCounterpartyName t
    , "amountCents" .= txnAmountCents t
    , "direction" .= (if txnAmountCents t < 0 then "outgoing" else "incoming" :: Text)
    , "kind" .= txnKind t
    , "source" .= txnSource t
    , "rail" .= txnRail t
    , "railLabel" .= capitalize (railName (txnRail t))
    , "status" .= txnStatus t
    , "createdAt" .= txnCreatedAt t
    , "postedAt" .= txnPostedAt t
    , "estimatedDeliveryDate" .= txnEstimatedDeliveryDate t
    , "failedAt" .= txnFailedAt t
    , "reasonForFailure" .= txnReasonForFailure t
    , "externalMemo" .= txnExternalMemo t
    , "bankDescription" .= txnBankDescription t
    , "initiatedBy" .= txnInitiatedBy t
    , "resourceVersion" .= txnResourceVersion t
    , "obligation" .= (txnObligationId t >>= \o -> obligationJson o <$> Map.lookup o (cObligations ctx))
    , "impact" .= case Map.findWithDefault [] k (cImpacts ctx) of
        (i : _) ->
          object
            [ "incidentId" .= unIncidentKey (incidentImpactIncidentId i)
            , "impact" .= incidentImpactImpact i
            , "certainty" .= incidentImpactCertainty i
            , "explanation" .= incidentImpactExplanation i
            ]
        [] -> Null
    , "duplicateCaseIds" .= Map.findWithDefault [] k (cDuplicates ctx)
    ]
  where
    acct = Map.lookup (txnAccountId t) (cAccounts ctx)

obligationJson :: ObligationId -> Obligation -> Value
obligationJson (ObligationKey oid) o =
  object
    [ "id" .= oid
    , "kind" .= obligationKind o
    , "reference" .= obligationReference o
    , "description" .= obligationDescription o
    , "amountCents" .= obligationAmountCents o
    , "dueAt" .= obligationDueAt o
    , "employeeCount" .= obligationEmployeeCount o
    ]

incidentJson :: Entity Incident -> [IncidentUpdate] -> Map PartnerBankId Text -> Value
incidentJson (Entity (IncidentKey iid) i) updates banks =
  object
    [ "id" .= iid
    , "title" .= incidentTitle i
    , "summary" .= incidentSummary i
    , "status" .= incidentStatus i
    , "severity" .= incidentSeverity i
    , "partnerBanks" .= [object ["id" .= b, "name" .= Map.findWithDefault b (PartnerBankKey b) banks] | b <- unJSONB (incidentPartnerBankIds i)]
    , "rails" .= [object ["id" .= r, "label" .= railName r, "restored" .= (r `elem` unJSONB (incidentRestoredRails i))] | r <- unJSONB (incidentRails i)]
    , "directions" .= unJSONB (incidentDirections i)
    , "windowStart" .= incidentWindowStart i
    , "windowEnd" .= incidentWindowEnd i
    , "resolvedAt" .= incidentResolvedAt i
    , "createdAt" .= incidentCreatedAt i
    , "lastUpdateAt" .= case updates of
        [] -> Nothing
        xs -> Just (maximum (map incidentUpdatePublishedAt xs))
    , "updates"
        .= [ object
               [ "status" .= incidentUpdateStatus u
               , "body" .= incidentUpdateBody u
               , "customerAction" .= incidentUpdateCustomerAction u
               , "publishedAt" .= incidentUpdatePublishedAt u
               ]
           | u <- sortOn (Down . incidentUpdatePublishedAt) updates
           ]
    ]

loadIncidents :: DB [(Entity Incident, [IncidentUpdate])]
loadIncidents = do
  incs <- selectList [IncidentStatus !=. "draft"] [Desc IncidentWindowStart]
  ups <- selectList [] [Asc IncidentUpdatePublishedAt]
  let byInc = Map.fromListWith (flip (++)) [(incidentUpdateIncidentId u, [u]) | Entity _ u <- ups]
  pure [(e, Map.findWithDefault [] (entityKey e) byInc) | e <- incs]

-- | Summarize a set of impacts: amounts are split into confirmed vs estimated.
impactSummary :: [IncidentImpact] -> Value
impactSummary is =
  object
    [ "transactions" .= length is
    , "amountCents" .= sum (map incidentImpactAmountCents is)
    , "confirmedCents" .= sum [incidentImpactAmountCents i | i <- is, incidentImpactCertainty i == "confirmed"]
    , "estimatedCents" .= sum [incidentImpactAmountCents i | i <- is, incidentImpactCertainty i == "estimated"]
    , "byImpact"
        .= object
          [ K.fromText k .= object ["count" .= length xs, "amountCents" .= sum (map incidentImpactAmountCents xs)]
          | k <- ["cancelled", "delayed", "at_risk", "completed_late"]
          , let xs = filter ((== k) . incidentImpactImpact) is
          ]
    ]

-- Session -------------------------------------------------------------------------

userJson :: Entity AppUser -> Maybe Organization -> Value
userJson (Entity (AppUserKey uidT) u) morg =
  object
    [ "id" .= uidT
    , "name" .= appUserName u
    , "email" .= appUserEmail u
    , "role" .= appUserRole u
    , "title" .= appUserTitle u
    , "orgId" .= fmap unOrganizationKey (appUserOrgId u)
    , "orgName" .= fmap organizationName morg
    , "interface" .= (if appUserRole u `elem` ["ops_agent", "ops_lead"] then "ops" else "customer" :: Text)
    ]

me :: Actor -> DB Value
me a = do
  morg <- maybe (pure Nothing) get (appUserOrgId (entityVal a))
  pure (userJson a morg)

-- | Demo personas shown in the persona switcher (hand-crafted orgs only).
personas :: DB Value
personas = do
  -- The demo personas, plus the viewer for a local Mercury sandbox import if one exists.
  let order = ["halcyon-priya", "halcyon-marcus", "fernway-daniel", "tallgrass-rosa", "orbital-ines", "marrow-eli", "sandbox-viewer", "ops-jordan", "ops-sam"] :: [Text]
  users <- selectList [AppUserId <-. map AppUserKey order] []
  orgs <- Map.fromList . map (\(Entity k o) -> (k, o)) <$> selectList [] []
  let rank e = length (takeWhile (/= unAppUserKey (entityKey e)) order)
  pure (toArray [userJson e (appUserOrgId (entityVal e) >>= (`Map.lookup` orgs)) | e <- sortOn rank users])

-- Customer --------------------------------------------------------------------------

customerOverview :: Actor -> DB Value
customerOverview a = do
  org <- orgOf a
  now <- getNow
  ctx <- loadCtx (Just org)
  txns <- selectList [TxnOrgId ==. org] [Desc TxnCreatedAt]
  obligations <- selectList [ObligationOrgId ==. org, ObligationDueAt >=. now, ObligationDueAt <=. addUTCTime (31 * nominalDay) now] [Asc ObligationDueAt]
  tasks <- selectList [RecoveryTaskOrgId ==. org] []
  cases <- selectList [DuplicateCaseOrgId ==. org] []
  incidents <- loadIncidents
  orgRow <- get org
  let pendingT = [e | e@(Entity _ t) <- txns, txnStatus t == "pending"]
      balance aid =
        let settled = sum [txnAmountCents t | Entity _ t <- txns, txnAccountId t == aid, txnStatus t == "sent"]
            pendingDebits = sum [txnAmountCents t | Entity _ t <- pendingT, txnAccountId t == aid, txnAmountCents t < 0]
         in (settled, pendingDebits)
      accountRows =
        [ ( cur + pend
          , object
            [ "id" .= unAccountKey k
            , "name" .= accountName acct
            , "kind" .= accountKind acct
            , "last4" .= accountLast4 acct
            , "partnerBank" .= Map.lookup (accountPartnerBankId acct) (cBanks ctx)
            , "partnerBankId" .= unPartnerBankKey (accountPartnerBankId acct)
            , "currentCents" .= cur
            , "availableCents" .= (cur + pend)
            ]
          )
        | (k, acct) <- Map.toList (cAccounts ctx)
        , let (settled, pend) = balance k
              cur = accountOpeningCents acct + settled
        ]
      allImpacts = concat (Map.elems (cImpacts ctx))
      activeIds = Set.fromList [k | (Entity k i, _) <- incidents, incidentStatus i /= "resolved"]
      liveObligationPayments oid = [t | Entity _ t <- txns, txnObligationId t == Just oid, txnStatus t `elem` ["pending", "sent"]]
      openTasks = [t | Entity _ t <- tasks, recoveryTaskStatus t == "open"]
  pure $
    object
      [ "org"
          .= object
            [ "id" .= unOrganizationKey org
            , "name" .= fmap organizationName orgRow
            , "industry" .= fmap organizationIndustry orgRow
            , "description" .= fmap organizationDescription orgRow
            , "dataSource" .= (if unOrganizationKey org == "mercury-sandbox" then "mercury_sandbox" else "simulation" :: Text)
            ]
      , "now" .= now
      , "accounts" .= map snd accountRows
      , "totals" .= object ["availableCents" .= sum (map fst accountRows)]
      , "pending"
          .= object
            [ "incomingCents" .= sum [txnAmountCents t | Entity _ t <- pendingT, txnAmountCents t > 0]
            , "incomingCount" .= length [() | Entity _ t <- pendingT, txnAmountCents t > 0]
            , "outgoingCents" .= sum [abs (txnAmountCents t) | Entity _ t <- pendingT, txnAmountCents t < 0]
            , "outgoingCount" .= length [() | Entity _ t <- pendingT, txnAmountCents t < 0]
            ]
      , "upcoming"
          .= [ object
                 [ "obligation" .= obligationJson k o
                 , "counterpartyId" .= unCounterpartyKey (obligationCounterpartyId o)
                 , "covered" .= not (null (liveObligationPayments k))
                 , "paymentStatuses" .= map txnStatus (liveObligationPayments k)
                 ]
             | Entity k o <- obligations
             ]
      , "incidents"
          .= [ object
                 [ "incident" .= incidentJson e ups (cBanks ctx)
                 , "impact" .= impactSummary [i | i <- allImpacts, incidentImpactIncidentId i == entityKey e]
                 ]
             | (e, ups) <- incidents
             , entityKey e `Set.member` activeIds || any ((== entityKey e) . incidentImpactIncidentId) allImpacts
             ]
      , "impact" .= impactSummary [i | i <- allImpacts, incidentImpactIncidentId i `Set.member` activeIds || incidentImpactImpact i `elem` ["cancelled", "delayed"]]
      , "recovery"
          .= object
            [ "open" .= length openTasks
            , "openCustomer" .= length [() | t <- openTasks, recoveryTaskOwner t == "customer"]
            , "openMercury" .= length [() | t <- openTasks, recoveryTaskOwner t == "mercury"]
            , "done" .= length [() | Entity _ t <- tasks, recoveryTaskStatus t /= "open"]
            , "total" .= length tasks
            , "nextDueAt" .= case mapMaybe recoveryTaskDueAt openTasks of
                [] -> Nothing
                xs -> Just (minimum xs)
            ]
      , "duplicates"
          .= object
            [ "open" .= length [() | Entity _ c <- cases, duplicateCaseStatus c == "open"]
            , "openExposureCents" .= sum [duplicateCaseExposureCents c | Entity _ c <- cases, duplicateCaseStatus c == "open"]
            ]
      , "recent" .= map (txnJson ctx) (take 8 txns)
      ]

customerIncidents :: Actor -> DB Value
customerIncidents a = do
  org <- orgOf a
  ctx <- loadCtx (Just org)
  incidents <- loadIncidents
  txns <- selectList [TxnOrgId ==. org] []
  let allImpacts = concat (Map.elems (cImpacts ctx))
      txnMap = Map.fromList [(k, e) | e@(Entity k _) <- txns]
  pure . toArray $
    [ object
        [ "incident" .= incidentJson e ups (cBanks ctx)
        , "impact" .= impactSummary mine
        , "affectedAccounts"
            .= Set.toList
              (Set.fromList [accountName acct <> " ••" <> accountLast4 acct | i <- mine, Just (Entity _ t) <- [Map.lookup (incidentImpactTxnId i) txnMap], Just acct <- [Map.lookup (txnAccountId t) (cAccounts ctx)]])
        , "yourBanks" .= Set.toList (Set.fromList [b | acct <- Map.elems (cAccounts ctx), Just b <- [Map.lookup (accountPartnerBankId acct) (cBanks ctx)]])
        , "transactions" .= [txnJson ctx te | i <- mine, Just te <- [Map.lookup (incidentImpactTxnId i) txnMap]]
        ]
    | (e, ups) <- incidents
    , let mine = [i | i <- allImpacts, incidentImpactIncidentId i == entityKey e]
    ]

data TxnFilter = TxnFilter
  { tfQuery :: Maybe Text
  , tfStatus :: Maybe Text
  , tfRail :: Maybe Text
  , tfImpact :: Maybe Text -- ^ any | none | cancelled | delayed | at_risk | completed_late | duplicate
  , tfDirection :: Maybe Text
  }

customerTransactions :: Actor -> TxnFilter -> DB Value
customerTransactions a flt = do
  org <- orgOf a
  ctx <- loadCtx (Just org)
  txns <- selectList ([TxnOrgId ==. org] ++ maybe [] (\s -> [TxnStatus ==. s]) (nonEmpty (tfStatus flt)) ++ maybe [] (\r -> [TxnRail ==. r]) (nonEmpty (tfRail flt))) [Desc TxnCreatedAt]
  let q = T.toLower . T.strip <$> nonEmpty (tfQuery flt)
      matchesQ (Entity (TxnKey tid) t) = case q of
        Nothing -> True
        Just s ->
          any (T.isInfixOf s . T.toLower) (catMaybesT [Just (txnCounterpartyName t), txnExternalMemo t, txnBankDescription t, Just tid])
            || s `T.isInfixOf` T.toLower (formatUsd (abs (txnAmountCents t)))
      impacts k = Map.findWithDefault [] k (cImpacts ctx)
      matchesImpact (Entity k _) = case nonEmpty (tfImpact flt) of
        Nothing -> True
        Just "any" -> not (null (impacts k))
        Just "none" -> null (impacts k)
        Just "duplicate" -> Map.member k (cDuplicates ctx)
        Just i -> any ((== i) . incidentImpactImpact) (impacts k)
      matchesDir (Entity _ t) = case nonEmpty (tfDirection flt) of
        Just "incoming" -> txnAmountCents t > 0
        Just "outgoing" -> txnAmountCents t < 0
        _ -> True
      rows = filter (\e -> matchesQ e && matchesImpact e && matchesDir e) txns
  pure (object ["transactions" .= map (txnJson ctx) rows, "total" .= length rows])
  where
    nonEmpty = \case
      Just t | not (T.null (T.strip t)) -> Just t
      _ -> Nothing
    catMaybesT = mapMaybe id

customerTransaction :: Actor -> Text -> DB Value
customerTransaction a tid = do
  org <- orgOf a
  te@(Entity k t) <- maybe (notFound "Not found.") pure =<< getEntity (TxnKey tid)
  if txnOrgId t /= org then notFound "Not found." else pure ()
  ctx <- loadCtx (Just org)
  history <- selectList [StatusHistoryTxnId ==. k] [Asc StatusHistoryOccurredAt, Asc StatusHistoryResourceVersion]
  cp <- maybe (pure Nothing) getEntity (txnCounterpartyId t)
  cases <- selectList ([DuplicateCaseTxnAId ==. k] ||. [DuplicateCaseTxnBId ==. k]) []
  related <- case txnObligationId t of
    Just o -> selectList [TxnObligationId ==. Just o, TxnId !=. k] [Asc TxnCreatedAt]
    Nothing -> pure []
  dupOthers <- selectList [TxnId <-. concat [[duplicateCaseTxnAId c, duplicateCaseTxnBId c] | Entity _ c <- cases], TxnId !=. k] []
  tasks <- selectList ([RecoveryTaskTxnId ==. Just k] ||. [RecoveryTaskDuplicateCaseId <-. map (Just . entityKey) cases]) [Asc RecoveryTaskPriority]
  incidents <- loadIncidents
  let impactIncident = case Map.findWithDefault [] k (cImpacts ctx) of
        (i : _) -> [incidentJson e ups (cBanks ctx) | (e, ups) <- incidents, entityKey e == incidentImpactIncidentId i]
        [] -> []
      relatedIds = Set.fromList (map entityKey related)
  pure $
    object
      [ "transaction" .= txnJson ctx te
      , "counterparty"
          .= fmap
            ( \(Entity (CounterpartyKey cid) c) ->
                object ["id" .= cid, "name" .= counterpartyName c, "category" .= counterpartyCategory c, "destinationLast4" .= counterpartyDestinationLast4 c]
            )
            cp
      , "history"
          .= [ object ["from" .= statusHistoryFromStatus h, "to" .= statusHistoryToStatus h, "at" .= statusHistoryOccurredAt h, "version" .= statusHistoryResourceVersion h, "eventId" .= statusHistoryEventId h]
             | Entity _ h <- history
             ]
      , "incident" .= case impactIncident of
          (x : _) -> x
          [] -> Null
      , "related" .= map (txnJson ctx) (related ++ [e | e <- dupOthers, entityKey e `Set.notMember` relatedIds])
      , "duplicates" .= map (duplicateJson ctx Map.empty) cases
      , "nextSteps" .= map taskJson tasks
      ]

duplicateJson :: Ctx -> Map TxnId (Entity Txn) -> Entity DuplicateCase -> Value
duplicateJson ctx txns (Entity (DuplicateCaseKey cid) c) =
  object
    [ "id" .= cid
    , "status" .= duplicateCaseStatus c
    , "score" .= duplicateCaseScore c
    , "confidence" .= duplicateCaseConfidence c
    , "conditional" .= duplicateCaseConditional c
    , "reasons" .= unJSONB (duplicateCaseReasons c)
    , "counterEvidence" .= unJSONB (duplicateCaseCounterEvidence c)
    , "riskSummary" .= duplicateCaseRiskSummary c
    , "exposureCents" .= duplicateCaseExposureCents c
    , "decisionNote" .= duplicateCaseDecisionNote c
    , "decidedBy" .= duplicateCaseDecidedBy c
    , "decidedAt" .= duplicateCaseDecidedAt c
    , "detectedAt" .= duplicateCaseDetectedAt c
    , "transactionIds" .= [unTxnKey (duplicateCaseTxnAId c), unTxnKey (duplicateCaseTxnBId c)]
    , "transactions" .= [txnJson ctx e | k <- [duplicateCaseTxnAId c, duplicateCaseTxnBId c], Just e <- [Map.lookup k txns]]
    , -- The one payment Mercury may stop for this case, by the same rule the cancel action enforces.
      "cancellationTargetId" .= case (Map.lookup (duplicateCaseTxnAId c) txns, Map.lookup (duplicateCaseTxnBId c) txns) of
        (Just (Entity (TxnKey ia) ta), Just (Entity (TxnKey ib) tb))
          | duplicateCaseStatus c == "confirmed" ->
              R.tvId <$> R.cancellationTarget (duplicateCaseConditional c) (txnView ia ta) (txnView ib tb)
        _ -> Nothing
    ]

customerDuplicates :: Actor -> DB Value
customerDuplicates a = do
  org <- orgOf a
  ctx <- loadCtx (Just org)
  cases <- selectList [DuplicateCaseOrgId ==. org] [Desc DuplicateCaseScore]
  txns <- selectList [TxnId <-. concat [[duplicateCaseTxnAId c, duplicateCaseTxnBId c] | Entity _ c <- cases]] []
  let txnMap = Map.fromList [(k, e) | e@(Entity k _) <- txns]
      rank c = (if duplicateCaseStatus c == "open" then 0 else 1 :: Int, Down (duplicateCaseScore c))
  pure (toArray [duplicateJson ctx txnMap e | e <- sortOn (rank . entityVal) cases])

taskJson :: Entity RecoveryTask -> Value
taskJson (Entity (RecoveryTaskKey tid) t) =
  object
    [ "id" .= tid
    , "kind" .= recoveryTaskKind t
    , "title" .= recoveryTaskTitle t
    , "detail" .= recoveryTaskDetail t
    , "owner" .= recoveryTaskOwner t
    , "ownerRole" .= recoveryTaskOwnerRole t
    , "dueAt" .= recoveryTaskDueAt t
    , "priority" .= recoveryTaskPriority t
    , "status" .= recoveryTaskStatus t
    , "completedBy" .= recoveryTaskCompletedBy t
    , "completedAt" .= recoveryTaskCompletedAt t
    , "createdAt" .= recoveryTaskCreatedAt t
    , "transactionId" .= fmap unTxnKey (recoveryTaskTxnId t)
    , "duplicateCaseId" .= fmap unDuplicateCaseKey (recoveryTaskDuplicateCaseId t)
    , "obligationId" .= fmap unObligationKey (recoveryTaskObligationId t)
    , "incidentId" .= fmap unIncidentKey (recoveryTaskIncidentId t)
    , "orgId" .= unOrganizationKey (recoveryTaskOrgId t)
    , "decisionBacked" .= (recoveryTaskKind t `elem` ["review_duplicate", "restore_authorization", "cancel_duplicate"])
    ]

taskOrder :: Entity RecoveryTask -> (Int, Int, Bool, Maybe UTCTime)
taskOrder (Entity _ t) = (if recoveryTaskStatus t == "open" then 0 else 1, recoveryTaskPriority t, recoveryTaskDueAt t == Nothing, recoveryTaskDueAt t)

customerRecovery :: Actor -> DB Value
customerRecovery a = do
  org <- orgOf a
  tasks <- selectList [RecoveryTaskOrgId ==. org] []
  auths <- selectList [DrawdownAuthorizationOrgId ==. org] []
  cps <- Map.fromList . map (\(Entity k c) -> (k, c)) <$> selectList [CounterpartyOrgId ==. org] []
  users <- Map.fromList . map (\(Entity (AppUserKey k) u) -> (k, appUserName u)) <$> selectList [AppUserOrgId ==. Just org] []
  let total = length tasks
      done = length [() | Entity _ t <- tasks, recoveryTaskStatus t /= "open"]
  pure $
    object
      [ "tasks" .= map taskJson (sortOn taskOrder tasks)
      , "userNames" .= users
      , "progress" .= object ["done" .= done, "total" .= total, "percent" .= (if total == 0 then 100 else (done * 100) `div` total)]
      , "authorizations"
          .= [ object
                 [ "id" .= aid
                 , "counterpartyName" .= maybe "" counterpartyName (Map.lookup (drawdownAuthorizationCounterpartyId x) cps)
                 , "limitCents" .= drawdownAuthorizationLimitCents x
                 , "originalLimitCents" .= drawdownAuthorizationOriginalLimitCents x
                 , "reduced" .= (drawdownAuthorizationLimitCents x < drawdownAuthorizationOriginalLimitCents x)
                 , "updatedAt" .= drawdownAuthorizationUpdatedAt x
                 ]
             | Entity (DrawdownAuthorizationKey aid) x <- auths
             ]
      ]

customerPayees :: Actor -> DB Value
customerPayees a = do
  org <- orgOf a
  ctx <- loadCtx (Just org)
  cps <- selectList [CounterpartyOrgId ==. org] [Asc CounterpartyName]
  pure $
    object
      [ "accounts" .= [object ["id" .= unAccountKey k, "name" .= accountName x, "last4" .= accountLast4 x, "partnerBank" .= Map.lookup (accountPartnerBankId x) (cBanks ctx)] | (k, x) <- Map.toList (cAccounts ctx), accountKind x == "checking"]
      , "counterparties" .= [object ["id" .= cid, "name" .= counterpartyName c, "category" .= counterpartyCategory c] | Entity (CounterpartyKey cid) c <- cps, counterpartyCategory c /= "customer"]
      ]

-- Operations ----------------------------------------------------------------------------

opsDashboard :: Actor -> DB Value
opsDashboard a = do
  requireOpsView a
  impacts <- selectList [] []
  incidents <- loadIncidents
  cases <- selectList [] []
  tasks <- selectList [] []
  txns <- selectList [TxnId <-. map (incidentImpactTxnId . entityVal) impacts] []
  obls <- selectList [ObligationKind ==. "payroll_run"] []
  events <- selectList [] []
  let txnMap = Map.fromList [(k, t) | Entity k t <- txns]
      activeIds = Set.fromList [k | (Entity k i, _) <- incidents, incidentStatus i /= "resolved"]
      is = map entityVal impacts
      affectedOrgs = Set.fromList (map incidentImpactOrgId is)
      payrollObls = Map.fromList [(k, o) | Entity k o <- obls]
      payrollAtRisk =
        Set.fromList
          [ o
          | i <- is
          , incidentImpactImpact i `elem` ["cancelled", "delayed", "at_risk"]
          , Just t <- [Map.lookup (incidentImpactTxnId i) txnMap]
          , Just o <- [txnObligationId t]
          , Map.member o payrollObls
          ]
      payrollExposure = sum [obligationAmountCents o | (k, o) <- Map.toList payrollObls, k `Set.member` payrollAtRisk]
      payrollEmployees = sum [fromMaybe 0 (obligationEmployeeCount o) | (k, o) <- Map.toList payrollObls, k `Set.member` payrollAtRisk]
      orgTasks = [t | Entity _ t <- tasks, recoveryTaskOrgId t `Set.member` affectedOrgs]
      doneTasks = length [() | t <- orgTasks, recoveryTaskStatus t /= "open"]
      unresolvedOrgs = Set.fromList [recoveryTaskOrgId t | Entity _ t <- tasks, recoveryTaskStatus t == "open"]
      openCases = [c | Entity _ c <- cases, duplicateCaseStatus c == "open"]
      outcomeCounts = Map.fromListWith (+) [(webhookEventOutcome e, 1 :: Int) | Entity _ e <- events]
      deliveries = sum [webhookEventDeliveryCount e | Entity _ e <- events]
  pure $
    object
      [ "affectedBusinesses" .= Set.size affectedOrgs
      , "affectedTransactions" .= length is
      , "impact" .= impactSummary is
      , "payroll" .= object ["exposureCents" .= payrollExposure, "runs" .= Set.size payrollAtRisk, "employees" .= payrollEmployees]
      , "duplicates"
          .= object
            [ "open" .= length openCases
            , "openExposureCents" .= sum (map duplicateCaseExposureCents openCases)
            , "high" .= length [() | c <- openCases, duplicateCaseConfidence c == "high"]
            , "confirmed" .= length [() | Entity _ c <- cases, duplicateCaseStatus c == "confirmed"]
            , "prevented" .= length [() | Entity _ c <- cases, duplicateCaseStatus c == "resolved", maybe False ("Prevented" `T.isPrefixOf`) (duplicateCaseDecisionNote c)]
            , "total" .= length cases
            ]
      , "recovery"
          .= object
            [ "unresolvedBusinesses" .= Set.size unresolvedOrgs
            , "tasksDone" .= doneTasks
            , "tasksTotal" .= length orgTasks
            , "percent" .= (if null orgTasks then 0 else (doneTasks * 100) `div` length orgTasks)
            , "mercuryOpen" .= length [() | Entity _ t <- tasks, recoveryTaskStatus t == "open", recoveryTaskOwner t == "mercury"]
            ]
      , "events" .= object ["received" .= length events, "deliveries" .= deliveries, "byOutcome" .= outcomeCounts]
      , "activeIncidents" .= Set.size activeIds
      , "byRail"
          .= Map.fromListWith
            (+)
            [(txnRail t, incidentImpactAmountCents i) | i <- is, Just t <- [Map.lookup (incidentImpactTxnId i) txnMap]]
      ]

opsIncidents :: Actor -> DB Value
opsIncidents a = do
  requireOpsView a
  incidents <- loadIncidents
  banks <- Map.fromList . map (\(Entity k b) -> (k, partnerBankName b)) <$> selectList [] []
  impacts <- selectList [] []
  pure . toArray $
    [ object
        [ "incident" .= incidentJson e ups banks
        , "impact" .= impactSummary mine
        , "businesses" .= Set.size (Set.fromList (map incidentImpactOrgId mine))
        ]
    | (e, ups) <- incidents
    , let mine = [i | Entity _ i <- impacts, incidentImpactIncidentId i == entityKey e]
    ]

opsCustomers :: Actor -> DB Value
opsCustomers a = do
  requireOpsView a
  orgs <- selectList [] [Asc OrganizationName]
  impacts <- selectList [] []
  tasks <- selectList [] []
  cases <- selectList [] []
  accounts <- selectList [] []
  let byOrg f xs = Map.fromListWith (++) [(f x, [x]) | x <- xs]
      imp = byOrg incidentImpactOrgId (map entityVal impacts)
      tsk = byOrg recoveryTaskOrgId (map entityVal tasks)
      cs = byOrg duplicateCaseOrgId (map entityVal cases)
      banksFor o = Set.toList (Set.fromList [unPartnerBankKey (accountPartnerBankId x) | Entity _ x <- accounts, accountOrgId x == o])
  pure . toArray $
      [ object
          [ "id" .= unOrganizationKey k
          , "name" .= organizationName o
          , "industry" .= organizationIndustry o
          , "partnerBanks" .= banksFor k
          , "impact" .= impactSummary is
          , "openTasks" .= length [() | t <- ts, recoveryTaskStatus t == "open"]
          , "doneTasks" .= length [() | t <- ts, recoveryTaskStatus t /= "open"]
          , "openDuplicates" .= length [() | c <- dcs, duplicateCaseStatus c == "open"]
          , "status" .= statusFor is ts
          ]
      | Entity k o <- orgs
      , let is = Map.findWithDefault [] k imp
            ts = Map.findWithDefault [] k tsk
            dcs = Map.findWithDefault [] k cs
      ]
  where
    statusFor is ts
      | null is && null ts = "unaffected" :: Text
      | any ((== "open") . recoveryTaskStatus) ts = "recovering"
      | any ((`elem` ["delayed", "at_risk"]) . incidentImpactImpact) is = "monitoring"
      | otherwise = "recovered"

opsCustomer :: Actor -> Text -> DB Value
opsCustomer a orgT = do
  requireOpsView a
  let org = OrganizationKey orgT
  o <- maybe (notFound "Not found.") pure =<< get org
  ctx <- loadCtx (Just org)
  txns <- selectList [TxnOrgId ==. org] [Desc TxnCreatedAt]
  tasks <- selectList [RecoveryTaskOrgId ==. org] []
  cases <- selectList [DuplicateCaseOrgId ==. org] [Desc DuplicateCaseScore]
  audit <- selectList [AuditLogOrgId ==. Just orgT] [Desc AuditLogAt, Desc AuditLogId]
  history <- selectList [StatusHistoryOrgId ==. org] [Desc StatusHistoryOccurredAt]
  events <- selectList [WebhookEventOrgId ==. Just orgT] [Desc WebhookEventReceivedAt]
  users <- selectList [AppUserOrgId ==. Just org] []
  auths <- selectList [DrawdownAuthorizationOrgId ==. org] []
  let txnMap = Map.fromList [(k, e) | e@(Entity k _) <- txns]
      affected = [e | e@(Entity k _) <- txns, Map.member k (cImpacts ctx) || Map.member k (cDuplicates ctx)]
  pure $
    object
      [ "org" .= object ["id" .= orgT, "name" .= organizationName o, "industry" .= organizationIndustry o, "description" .= organizationDescription o]
      , "users" .= [object ["id" .= k, "name" .= appUserName u, "role" .= appUserRole u, "title" .= appUserTitle u] | Entity (AppUserKey k) u <- users]
      , "accounts" .= [object ["id" .= unAccountKey k, "name" .= accountName x, "last4" .= accountLast4 x, "partnerBank" .= Map.lookup (accountPartnerBankId x) (cBanks ctx)] | (k, x) <- Map.toList (cAccounts ctx)]
      , "impact" .= impactSummary (concat (Map.elems (cImpacts ctx)))
      , "affectedTransactions" .= map (txnJson ctx) affected
      , "duplicates" .= map (duplicateJson ctx txnMap) cases
      , "tasks" .= map taskJson (sortOn taskOrder tasks)
      , "authorizations" .= [object ["id" .= k, "limitCents" .= drawdownAuthorizationLimitCents x, "originalLimitCents" .= drawdownAuthorizationOriginalLimitCents x] | Entity (DrawdownAuthorizationKey k) x <- auths]
      , "statusHistory"
          .= [ object
                 [ "transactionId" .= unTxnKey (statusHistoryTxnId h)
                 , "counterpartyName" .= maybe "" (txnCounterpartyName . entityVal) (Map.lookup (statusHistoryTxnId h) txnMap)
                 , "from" .= statusHistoryFromStatus h
                 , "to" .= statusHistoryToStatus h
                 , "at" .= statusHistoryOccurredAt h
                 , "version" .= statusHistoryResourceVersion h
                 , "eventId" .= statusHistoryEventId h
                 ]
             | Entity _ h <- take 60 history
             ]
      , "audit" .= map auditJson (take 100 audit)
      , "events" .= map eventJson (take 50 events)
      ]

opsTasks :: Actor -> DB Value
opsTasks a = do
  requireOpsView a
  tasks <- selectList [RecoveryTaskOwner ==. "mercury"] []
  orgs <- Map.fromList . map (\(Entity k o) -> (k, organizationName o)) <$> selectList [] []
  pure . toArray $
    [ case taskJson e of
        Object o -> Object (o <> fromPairs ["orgName" .= Map.lookup (recoveryTaskOrgId (entityVal e)) orgs])
        v -> v
    | e <- sortOn taskOrder tasks
    ]
  where
    fromPairs ps = case object ps of
      Object o -> o
      _ -> mempty

auditJson :: Entity AuditLog -> Value
auditJson (Entity k l) =
  object
    [ "id" .= k
    , "at" .= auditLogAt l
    , "actorId" .= auditLogActorId l
    , "actorType" .= auditLogActorType l
    , "orgId" .= auditLogOrgId l
    , "action" .= auditLogAction l
    , "entityType" .= auditLogEntityType l
    , "entityId" .= auditLogEntityId l
    , "summary" .= auditLogSummary l
    , "before" .= auditLogBefore l
    , "after" .= auditLogAfter l
    ]

opsAudit :: Actor -> Maybe Text -> Maybe Text -> DB Value
opsAudit a morg mentity = do
  requireOpsView a
  rows <- selectList (maybe [] (\o -> [AuditLogOrgId ==. Just o]) morg ++ maybe [] (\e -> [AuditLogEntityId ==. e]) mentity) [Desc AuditLogAt, Desc AuditLogId, LimitTo 300]
  pure (toArray (map auditJson rows))

eventJson :: Entity WebhookEvent -> Value
eventJson (Entity (WebhookEventKey eid) e) =
  object
    [ "id" .= eid
    , "resourceType" .= webhookEventResourceType e
    , "resourceId" .= webhookEventResourceId e
    , "operationType" .= webhookEventOperationType e
    , "resourceVersion" .= webhookEventResourceVersion e
    , "occurredAt" .= webhookEventOccurredAt e
    , "receivedAt" .= webhookEventReceivedAt e
    , "deliveryCount" .= webhookEventDeliveryCount e
    , "outcome" .= webhookEventOutcome e
    , "outcomeDetail" .= webhookEventOutcomeDetail e
    , "orgId" .= webhookEventOrgId e
    , "payload" .= webhookEventPayload e
    ]

opsEvents :: Actor -> DB Value
opsEvents a = do
  requireOpsView a
  rows <- selectList [] [Desc WebhookEventReceivedAt, LimitTo 200]
  pure (toArray (map eventJson rows))

-- Simulation ------------------------------------------------------------------------

simulationView :: DB Value
simulationView = do
  (now, done) <- S.stepState
  let next = case [s | s <- S.steps, S.stepKey s `notElem` done] of
        (s : _) -> Just (S.stepKey s)
        [] -> Nothing
  pure $
    object
      [ "now" .= now
      , "next" .= next
      , "steps"
          .= [ object ["key" .= S.stepKey s, "title" .= S.stepTitle s, "description" .= S.stepDescription s, "clock" .= S.stepClock s, "done" .= (S.stepKey s `elem` done)]
             | s <- S.steps
             ]
      ]

toArray :: [Value] -> Value
toArray = toJSON

-- | Sentence-case a label for display in a table cell ("domestic wire" -> "Domestic wire").
capitalize :: Text -> Text
capitalize t = T.toUpper (T.take 1 t) <> T.drop 1 t
