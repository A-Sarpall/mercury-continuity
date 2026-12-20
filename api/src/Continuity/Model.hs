{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-missing-export-lists #-}

-- | Relational model (PostgreSQL via persistent).
--
-- * Every customer-owned row carries @orgId@. Tenant isolation is enforced in
--   "Continuity.Views" and "Continuity.Actions"; no customer query is issued
--   without an org filter taken from the authenticated user.
-- * Money is 'Cents' (bigint minor units). Transactions are signed
--   (negative = debit), matching Mercury's sign convention.
-- * Transaction rows mirror Mercury's Transaction object (same status and kind
--   enums, same field names), so a sandbox sync and the local simulator write
--   identical shapes.
-- * Mercury's API has no partner-bank field; 'Account.partnerBankId' is an
--   internal mapping that Mercury has and an external app would not.
module Continuity.Model where

import Continuity.Domain.Duplicates (Reason)
import Continuity.Json (JSONB)
import Continuity.Money (Cents)
import Data.Aeson (Value)
import Data.Map.Strict (Map)
import Data.Text (Text)
import Data.Time (UTCTime)
import Database.Persist.Postgresql.JSON ()
import Database.Persist.TH

share
  [mkPersist sqlSettings, mkMigrate "migrateAll"]
  [persistLowerCase|
Organization sql=organizations
  Id Text
  name Text
  industry Text
  description Text

AppUser sql=users
  Id Text
  orgId OrganizationId Maybe
  name Text
  email Text
  role Text
  title Text

PartnerBank sql=partner_banks
  Id Text
  name Text

Account sql=accounts
  Id Text
  orgId OrganizationId
  name Text
  kind Text
  last4 Text
  partnerBankId PartnerBankId
  openingCents Cents

Counterparty sql=counterparties
  Id Text
  orgId OrganizationId
  name Text
  category Text
  destinationFingerprint Text Maybe
  destinationLast4 Text Maybe

Obligation sql=obligations
  Id Text
  orgId OrganizationId
  counterpartyId CounterpartyId
  kind Text
  reference Text
  description Text
  amountCents Cents
  dueAt UTCTime
  employeeCount Int Maybe

Txn sql=transactions
  Id Text
  orgId OrganizationId
  accountId AccountId
  counterpartyId CounterpartyId Maybe
  counterpartyName Text
  amountCents Cents
  kind Text
  rail Text
  status Text
  createdAt UTCTime
  postedAt UTCTime Maybe
  estimatedDeliveryDate UTCTime Maybe
  failedAt UTCTime Maybe
  reasonForFailure Text Maybe
  bankDescription Text Maybe
  externalMemo Text Maybe
  note Text Maybe
  trackingNumber Text Maybe
  obligationId ObligationId Maybe
  initiatedBy Text
  resourceVersion Int
  fieldVersions (JSONB (Map Text Int))
  source Text

StatusHistory sql=transaction_status_history
  txnId TxnId
  orgId OrganizationId
  fromStatus Text Maybe
  toStatus Text
  resourceVersion Int
  occurredAt UTCTime
  eventId Text Maybe

WebhookEvent sql=webhook_events
  Id Text
  resourceType Text
  resourceId Text
  operationType Text
  resourceVersion Int
  occurredAt UTCTime
  payload Value
  receivedAt UTCTime
  deliveryCount Int
  outcome Text
  outcomeDetail Text
  orgId Text Maybe

Incident sql=incidents
  Id Text
  title Text
  summary Text
  status Text
  severity Text
  partnerBankIds (JSONB [Text])
  rails (JSONB [Text])
  restoredRails (JSONB [Text])
  directions (JSONB [Text])
  windowStart UTCTime
  windowEnd UTCTime Maybe
  resolvedAt UTCTime Maybe
  createdBy Text Maybe
  createdAt UTCTime
  sourceNote Text Maybe

IncidentUpdate sql=incident_updates
  incidentId IncidentId
  status Text
  body Text
  customerAction Text Maybe
  publishedAt UTCTime
  authorId Text Maybe

IncidentImpact sql=incident_impacts
  incidentId IncidentId
  txnId TxnId
  orgId OrganizationId
  impact Text
  certainty Text
  amountCents Cents
  explanation Text
  UniqueImpact incidentId txnId

DuplicateCase sql=duplicate_cases
  Id Text
  orgId OrganizationId
  pairKey Text
  txnAId TxnId
  txnBId TxnId
  score Int
  confidence Text
  reasons (JSONB [Reason])
  counterEvidence (JSONB [Reason])
  riskSummary Text
  exposureCents Cents
  conditional Bool
  status Text
  decisionNote Text Maybe
  decidedBy Text Maybe
  decidedAt UTCTime Maybe
  detectedAt UTCTime
  UniqueDuplicatePair orgId pairKey

RecoveryTask sql=recovery_tasks
  Id Text
  orgId OrganizationId
  incidentId IncidentId Maybe
  dedupeKey Text
  kind Text
  title Text
  detail Text
  owner Text
  ownerRole Text
  dueAt UTCTime Maybe
  priority Int
  txnId TxnId Maybe
  duplicateCaseId DuplicateCaseId Maybe
  obligationId ObligationId Maybe
  status Text
  completedBy Text Maybe
  completedAt UTCTime Maybe
  createdAt UTCTime
  UniqueTaskKey orgId dedupeKey

DrawdownAuthorization sql=drawdown_authorizations
  Id Text
  orgId OrganizationId
  counterpartyId CounterpartyId
  accountId AccountId
  limitCents Cents
  originalLimitCents Cents
  updatedAt UTCTime

AuditLog sql=audit_log
  at UTCTime
  actorId Text
  actorType Text
  orgId Text Maybe
  action Text
  entityType Text
  entityId Text
  summary Text
  before Value Maybe
  after Value Maybe

SimulationState sql=simulation_state
  Id Int
  now UTCTime
  completedSteps (JSONB [Text])
  seedVersion Text
|]
