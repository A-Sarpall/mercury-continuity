-- | Derived state: obligation links, incident impacts, duplicate cases and
-- recovery tasks.
--
-- 'recomputeOrg' is the single entry point. It is deterministic and
-- idempotent: the same transactions, incidents and decisions always produce
-- the same rows, so it runs after every event, customer action and simulator
-- step. Human decisions (a dismissed duplicate, a completed task) are
-- /inputs/ to recomputation and are never overwritten by it.
module Continuity.Services
  ( recomputeOrg
  , recomputeAll
  , classifyScope
  , scopeOf
  , paymentFacts
  , direction
  , duplicateLookbackDays
  , txnView
  ) where

import Continuity.App
import Continuity.Audit qualified as Audit
import Continuity.Domain.Duplicates qualified as D
import Continuity.Domain.Impact qualified as I
import Continuity.Domain.Recovery qualified as R
import Continuity.Json
import Continuity.Model
import Control.Monad (forM, forM_, unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson ((.=))
import Data.Aeson qualified as A
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (UTCTime, addUTCTime, nominalDay)
import Database.Esqueleto.Experimental qualified as E
import Database.Persist

duplicateLookbackDays :: Double
duplicateLookbackDays = 30

stableId :: Text -> [Text] -> Text
stableId prefix parts = prefix <> "_" <> T.take 16 (T.pack (show (hash (encodeUtf8 (T.intercalate ":" parts)) :: Digest SHA256)))

direction :: Txn -> Text
direction t = if txnAmountCents t < 0 then "outgoing" else "incoming"

daysAgo :: Double -> UTCTime -> UTCTime
daysAgo n = addUTCTime (negate (realToFrac n) * nominalDay)

-- Obligation reconciliation --------------------------------------------------

-- | Link outgoing payments to bills / payroll runs by counterparty + reference
-- token (e.g. a payment memo citing @INV-2231@ settles obligation INV-2231).
linkObligations :: OrganizationId -> DB ()
linkObligations org = do
  obligations <- selectList [ObligationOrgId ==. org] []
  unless (null obligations) $ do
    txns <- selectList [TxnOrgId ==. org, TxnObligationId ==. Nothing, TxnAmountCents <. 0] []
    forM_ txns $ \(Entity k t) -> do
      let memo = D.referenceTokens (fromMaybe "" (txnExternalMemo t))
          match =
            find
              ( \(Entity _ o) ->
                  Just (obligationCounterpartyId o) == txnCounterpartyId t
                    && not (Set.null (Set.intersection memo (D.referenceTokens (obligationReference o))))
              )
              obligations
      forM_ match $ \(Entity ok _) -> update k [TxnObligationId =. Just ok]

-- Incident impact ------------------------------------------------------------

scopeOf :: Incident -> I.Scope
scopeOf i =
  I.Scope
    { I.scopeBanks = unJSONB (incidentPartnerBankIds i)
    , I.scopeRails = unJSONB (incidentRails i)
    , I.scopeRestored = unJSONB (incidentRestoredRails i)
    , I.scopeDirections = unJSONB (incidentDirections i)
    , I.scopeStart = incidentWindowStart i
    , I.scopeEnd = incidentWindowEnd i
    }

facts :: Text -> Txn -> I.TxnFacts
facts bank t =
  I.TxnFacts
    { I.tfBank = bank
    , I.tfRail = txnRail t
    , I.tfDirection = direction t
    , I.tfStatus = txnStatus t
    , I.tfAmount = txnAmountCents t
    , I.tfCreatedAt = txnCreatedAt t
    , I.tfEta = txnEstimatedDeliveryDate t
    , I.tfPostedAt = txnPostedAt t
    , I.tfFailedAt = txnFailedAt t
    }

-- | Classify every transaction in scope (optionally one org) against a scope.
classifyScope :: I.Scope -> UTCTime -> Maybe OrganizationId -> DB [(Entity Txn, I.ImpactResult)]
classifyScope scope now morg = do
  rows <- E.select $ do
    (t E.:& a) <-
      E.from $ E.table @Txn `E.innerJoin` E.table @Account `E.on` (\(t E.:& a) -> t E.^. TxnAccountId E.==. a E.^. AccountId)
    E.where_ (a E.^. AccountPartnerBankId `E.in_` E.valList (map PartnerBankKey (I.scopeBanks scope)))
    E.where_ (t E.^. TxnRail `E.in_` E.valList (I.scopeRails scope))
    forM_ morg $ \org -> E.where_ (t E.^. TxnOrgId E.==. E.val org)
    pure (t, a E.^. AccountPartnerBankId)
  pure
    [ (et, r)
    | (et@(Entity _ t), E.Value bank) <- rows
    , Just r <- [I.classify scope now (facts (unPartnerBankKey bank) t)]
    ]

recomputeImpacts :: OrganizationId -> UTCTime -> DB ()
recomputeImpacts org now = do
  deleteWhere [IncidentImpactOrgId ==. org]
  incidents <- selectList [IncidentStatus !=. "draft"] [Asc IncidentWindowStart]
  forM_ incidents $ \(Entity ik inc) -> do
    rows <- classifyScope (scopeOf inc) now (Just org)
    forM_ rows $ \(Entity tk t, r) ->
      insert_
        IncidentImpact
          { incidentImpactIncidentId = ik
          , incidentImpactTxnId = tk
          , incidentImpactOrgId = org
          , incidentImpactImpact = I.impactText (I.irImpact r)
          , incidentImpactCertainty = I.certaintyText (I.irCertainty r)
          , incidentImpactAmountCents = abs (txnAmountCents t)
          , incidentImpactExplanation = I.irExplanation r
          }

-- Duplicates -----------------------------------------------------------------

paymentFacts :: Map.Map Text (Maybe Text) -> Set.Set Text -> Entity Txn -> Maybe D.PaymentFacts
paymentFacts fingerprints affected (Entity (TxnKey tid) t) = do
  rail <- D.parseRail (txnRail t)
  let cp = unCounterpartyKey <$> txnCounterpartyId t
  pure
    D.PaymentFacts
      { D.pfId = tid
      , D.pfAmount = abs (txnAmountCents t)
      , D.pfCounterpartyId = cp
      , D.pfCounterpartyName = txnCounterpartyName t
      , D.pfDestination = cp >>= \c -> Map.findWithDefault Nothing c fingerprints
      , D.pfRail = rail
      , D.pfStatus = txnStatus t
      , D.pfCreatedAt = txnCreatedAt t
      , D.pfReference = fromMaybe "" (txnExternalMemo t)
      , D.pfObligationId = unObligationKey <$> txnObligationId t
      , D.pfIncidentAffected = tid `Set.member` affected
      }

recomputeDuplicates :: OrganizationId -> UTCTime -> DB ()
recomputeDuplicates org now = do
  cps <- selectList [CounterpartyOrgId ==. org] []
  let fingerprints = Map.fromList [(unCounterpartyKey k, counterpartyDestinationFingerprint c) | Entity k c <- cps]
  affected <- Set.fromList . map (unTxnKey . incidentImpactTxnId . entityVal) <$> selectList [IncidentImpactOrgId ==. org] []
  outgoing <-
    selectList
      [TxnOrgId ==. org, TxnAmountCents <. 0, TxnRail /<-. ["card", "internal"], TxnCreatedAt >=. daysAgo 120 now]
      []
  let recent = [e | e@(Entity _ t) <- outgoing, txnCreatedAt t >= daysAgo duplicateLookbackDays now]
      settled = [e | e@(Entity _ t) <- outgoing, txnStatus t == "sent"]
      toFacts = mapMaybe (paymentFacts fingerprints affected)
      matches = D.findDuplicates D.defaultConfig (toFacts settled) (toFacts recent)
      amounts = Map.fromList [(unTxnKey k, abs (txnAmountCents t)) | Entity k t <- outgoing]
      found = Map.fromList [(D.pairKey m, m) | m <- matches]
  existing <- Map.fromList . map (\e -> (duplicateCasePairKey (entityVal e), e)) <$> selectList [DuplicateCaseOrgId ==. org] []
  forM_ (Map.elems found) $ \m -> do
    let (a, b) = D.paymentIds m
        exposure = max (Map.findWithDefault 0 a amounts) (Map.findWithDefault 0 b amounts)
    case Map.lookup (D.pairKey m) existing of
      Just (Entity k _) ->
        update
          k
          [ DuplicateCaseScore =. D.score m
          , DuplicateCaseConfidence =. D.confidence m
          , DuplicateCaseReasons =. JSONB (D.reasons m)
          , DuplicateCaseCounterEvidence =. JSONB (D.counterEvidence m)
          , DuplicateCaseRiskSummary =. D.riskSummary m
          , DuplicateCaseExposureCents =. exposure
          , DuplicateCaseConditional =. D.conditional m
          ]
      Nothing -> do
        let cid = stableId "dup" [unOrganizationKey org, D.pairKey m]
        insertKey
          (DuplicateCaseKey cid)
          DuplicateCase
            { duplicateCaseOrgId = org
            , duplicateCasePairKey = D.pairKey m
            , duplicateCaseTxnAId = TxnKey a
            , duplicateCaseTxnBId = TxnKey b
            , duplicateCaseScore = D.score m
            , duplicateCaseConfidence = D.confidence m
            , duplicateCaseReasons = JSONB (D.reasons m)
            , duplicateCaseCounterEvidence = JSONB (D.counterEvidence m)
            , duplicateCaseRiskSummary = D.riskSummary m
            , duplicateCaseExposureCents = exposure
            , duplicateCaseConditional = D.conditional m
            , duplicateCaseStatus = "open"
            , duplicateCaseDecisionNote = Nothing
            , duplicateCaseDecidedBy = Nothing
            , duplicateCaseDecidedAt = Nothing
            , duplicateCaseDetectedAt = now
            }
        Audit.record
          (Audit.entry "duplicate-detector" "system" (Just (unOrganizationKey org)) "duplicate.detected" "duplicate_case" cid
            (T.toTitle (D.confidence m) <> " confidence (" <> T.pack (show (D.score m)) <> "): " <> D.riskSummary m))
  -- A case whose pair no longer matches (one payment cancelled or failed) is resolved.
  forM_ (Map.toList existing) $ \(key, Entity k c) ->
    when (isNothing (Map.lookup key found) && duplicateCaseStatus c `elem` ["open", "confirmed"]) $ do
      let note =
            if duplicateCaseStatus c == "confirmed"
              then "Prevented: the duplicate was cancelled before both payments completed."
              else "No longer a risk: one of the payments can no longer complete."
      update k [DuplicateCaseStatus =. "resolved", DuplicateCaseDecisionNote =. Just note]
      Audit.record
        (Audit.entry "duplicate-detector" "system" (Just (unOrganizationKey org)) "duplicate.auto_resolved" "duplicate_case" (unDuplicateCaseKey k) note)
          { Audit.eBefore = Just (A.object ["status" .= duplicateCaseStatus c])
          , Audit.eAfter = Just (A.object ["status" .= ("resolved" :: Text)])
          }

-- Recovery tasks ---------------------------------------------------------------

recomputeTasks :: OrganizationId -> UTCTime -> DB ()
recomputeTasks org now = do
  txns <- selectList [TxnOrgId ==. org] []
  cps <- Map.fromList . map (\(Entity k c) -> (k, counterpartyName c)) <$> selectList [CounterpartyOrgId ==. org] []
  obls <- selectList [ObligationOrgId ==. org] []
  impacts <- selectList [IncidentImpactOrgId ==. org] []
  cases <- selectList [DuplicateCaseOrgId ==. org] []
  auths <- selectList [DrawdownAuthorizationOrgId ==. org] []
  let tviews =
        Map.fromList
          [ ( tid
            , txnView tid t
            )
          | Entity (TxnKey tid) t <- txns
          ]
      oviews =
        Map.fromList
          [ ( oid
            , R.ObligationView
                { R.ovId = oid
                , R.ovKind = obligationKind o
                , R.ovDescription = obligationDescription o
                , R.ovReference = obligationReference o
                , R.ovDueAt = obligationDueAt o
                , R.ovCounterpartyId = unCounterpartyKey (obligationCounterpartyId o)
                , R.ovCounterparty = Map.findWithDefault "" (obligationCounterpartyId o) cps
                }
            )
          | Entity (ObligationKey oid) o <- obls
          ]
      iviews = [R.ImpactView (unTxnKey (incidentImpactTxnId i)) (incidentImpactImpact i) | Entity _ i <- impacts]
      incidentFor = Map.fromList [(unTxnKey (incidentImpactTxnId i), incidentImpactIncidentId i) | Entity _ i <- impacts]
      dviews =
        [ R.DuplicateView
            { R.dvId = cid
            , R.dvStatus = duplicateCaseStatus c
            , R.dvTxnA = unTxnKey (duplicateCaseTxnAId c)
            , R.dvTxnB = unTxnKey (duplicateCaseTxnBId c)
            , R.dvCounterparty = maybe "" R.tvCounterparty (Map.lookup (unTxnKey (duplicateCaseTxnAId c)) tviews)
            , R.dvExposure = duplicateCaseExposureCents c
            , R.dvDecidedBy = duplicateCaseDecidedBy c
            , R.dvConditional = duplicateCaseConditional c
            }
        | Entity (DuplicateCaseKey cid) c <- cases
        , -- auto-resolved "no longer a risk" cases generate nothing; their review task closes itself
          not (duplicateCaseStatus c == "resolved" && maybe False ("No longer" `T.isPrefixOf`) (duplicateCaseDecisionNote c))
        ]
      aviews =
        [ R.AuthorizationView
            { R.avId = aid
            , R.avCounterpartyId = unCounterpartyKey (drawdownAuthorizationCounterpartyId a)
            , R.avCounterparty = Map.findWithDefault "" (drawdownAuthorizationCounterpartyId a) cps
            , R.avLimit = drawdownAuthorizationLimitCents a
            , R.avOriginalLimit = drawdownAuthorizationOriginalLimitCents a
            }
        | Entity (DrawdownAuthorizationKey aid) a <- auths
        ]
      specs = R.generate now tviews oviews iviews dviews aviews
  fallbackIncident <- case impacts of
    (Entity _ i : _) -> pure (Just (incidentImpactIncidentId i))
    [] -> fmap entityKey <$> selectFirst [IncidentStatus !=. "draft"] [Desc IncidentWindowStart]
  existing <- Map.fromList . map (\e -> (recoveryTaskDedupeKey (entityVal e), e)) <$> selectList [RecoveryTaskOrgId ==. org] []
  seen <- forM specs $ \s -> do
    let incident = maybe fallbackIncident Just (R.tsTxnId s >>= (`Map.lookup` incidentFor))
        common =
          [ RecoveryTaskIncidentId =. incident
          , RecoveryTaskKind =. R.tsKind s
          , RecoveryTaskTitle =. R.tsTitle s
          , RecoveryTaskDetail =. R.tsDetail s
          , RecoveryTaskOwner =. R.tsOwner s
          , RecoveryTaskOwnerRole =. R.tsOwnerRole s
          , RecoveryTaskDueAt =. R.tsDueAt s
          , RecoveryTaskPriority =. R.tsPriority s
          , RecoveryTaskTxnId =. (TxnKey <$> R.tsTxnId s)
          , RecoveryTaskDuplicateCaseId =. (DuplicateCaseKey <$> R.tsDuplicateId s)
          , RecoveryTaskObligationId =. (ObligationKey <$> R.tsObligationId s)
          ]
    k <- case Map.lookup (R.tsKey s) existing of
      Just (Entity k _) -> update k common >> pure k
      Nothing -> do
        let tid = stableId "task" [unOrganizationKey org, R.tsKey s]
            k = RecoveryTaskKey tid
        insertKey k (RecoveryTask org Nothing (R.tsKey s) "" "" "" "" "" Nothing 2 Nothing Nothing Nothing "open" Nothing Nothing now)
        update k common
        Audit.record (Audit.entry "recovery-planner" "system" (Just (unOrganizationKey org)) "task.created" "recovery_task" tid (R.tsTitle s))
        pure k
    when (R.tsSatisfied s) $ do
      current <- get k
      when (fmap recoveryTaskStatus current == Just "open") $
        update k [RecoveryTaskStatus =. "done", RecoveryTaskCompletedBy =. Just (fromMaybe "system" (R.tsSatisfiedBy s)), RecoveryTaskCompletedAt =. Just now]
    pure (R.tsKey s)
  let seenSet = Set.fromList seen
  forM_ (Map.toList existing) $ \(key, Entity k t) ->
    when (not (key `Set.member` seenSet) && recoveryTaskStatus t == "open") $ do
      -- Not "done": nobody did it. The step simply stopped applying (e.g. the payment it
      -- would have stopped already went out, which the refund step then covers).
      update k [RecoveryTaskStatus =. "not_applicable", RecoveryTaskCompletedBy =. Just "system", RecoveryTaskCompletedAt =. Just now]
      Audit.record
        (Audit.entry "recovery-planner" "system" (Just (unOrganizationKey org)) "task.no_longer_needed" "recovery_task" (unRecoveryTaskKey k)
          ("Condition no longer applies: " <> recoveryTaskTitle t))

-- Entry points -----------------------------------------------------------------

recomputeOrg :: OrganizationId -> DB ()
recomputeOrg org = do
  now <- getNow
  linkObligations org
  recomputeImpacts org now
  recomputeDuplicates org now
  recomputeTasks org now

recomputeAll :: DB ()
recomputeAll = selectKeysList [] [Asc OrganizationId] >>= mapM_ recomputeOrg

-- | The recovery rules' read-only view of a transaction.
txnView :: Text -> Txn -> R.TxnView
txnView tid t =
  R.TxnView
    { R.tvId = tid
    , R.tvCounterparty = txnCounterpartyName t
    , R.tvAmount = txnAmountCents t
    , R.tvRail = txnRail t
    , R.tvStatus = txnStatus t
    , R.tvOutgoing = txnAmountCents t < 0
    , R.tvObligationId = unObligationKey <$> txnObligationId t
    , R.tvEta = txnEstimatedDeliveryDate t
    , R.tvCreatedAt = txnCreatedAt t
    }
