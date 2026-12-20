-- | Map Mercury sandbox data into Continuity's domain model.
--
-- 'plan' is pure: it turns validated API records into the exact rows that
-- would be written, plus a report of everything skipped or approximated.
-- 'apply' writes a plan into the local database as one clearly labelled,
-- read-only organization, replacing any previous import.
--
-- What maps directly: account kind and balances, transaction id, amount
-- (exact cents), status, kind, timestamps, memo, bank description, tracking
-- number, counterparty. The payment rail is derived from @kind@ and the
-- routing details exactly as event ingestion does ('Ev.deriveRail').
--
-- What cannot map, because the public API does not expose it:
-- the partner bank holding each account (needed for incident impact),
-- processor-level status inside the partner bank, and obligations (bills,
-- payroll runs). Imported accounts are attributed to an explicit
-- @unattributed@ partner bank, so no incident can ever claim them.
module Continuity.Mercury.Import
  ( Plan (..)
  , Issue (..)
  , Reconciliation (..)
  , plan
  , apply
  , importOrgId
  , importUserId
  , unattributedBank
  , importSource
  ) where

import Continuity.App (DB)
import Continuity.Audit qualified as Audit
import Continuity.Events (deriveRail)
import Continuity.Json
import Continuity.Mercury.Types
import Continuity.Model
import Continuity.Money
import Continuity.Services (recomputeOrg)
import Control.Monad (forM_)
import Data.Aeson (object, (.=))
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime)
import Database.Persist

importOrgId, importUserId, unattributedBank, importSource :: Text
importOrgId = "mercury-sandbox"
importUserId = "sandbox-viewer"
unattributedBank = "unattributed"
importSource = "mercury_sandbox"

data Issue = Issue {issueSubject :: Text, issueDetail :: Text}
  deriving stock (Eq, Show)

-- | Mercury's balances next to what Continuity derives from the imported rows.
data Reconciliation = Reconciliation
  { rcAccount :: Text
  , rcMercuryCurrent :: Cents
  , rcMercuryAvailable :: Cents
  , rcDerivedOpening :: Cents -- ^ current balance minus every settled imported transaction
  , rcContinuityAvailable :: Cents -- ^ current balance plus pending debits, as Continuity computes it
  }
  deriving stock (Eq, Show)

data Plan = Plan
  { planOrgName :: Text
  , planAccounts :: [(Text, Account)]
  , planCounterparties :: [(Text, Counterparty)]
  , planTxns :: [(Text, Txn)]
  , planSkipped :: [Issue]
  , planNotes :: [Issue]
  , planReconciliation :: [Reconciliation]
  , planRails :: Map.Map Text Int
  }

plan :: [MAccount] -> [MTransaction] -> Plan
plan accounts txns =
  Plan
    { planOrgName = maybe "Mercury sandbox organization" maLegalBusinessName (listToMaybe kept)
    , planAccounts = [(maId a, toAccount a) | a <- kept]
    , planCounterparties = counterparties
    , planTxns = [(mtId t, toTxn t) | t <- usable]
    , planSkipped = accountSkips <> txnSkips
    , planNotes = notes
    , planReconciliation = map reconcile kept
    , planRails = Map.fromListWith (+) [(rail t, 1) | t <- usable]
    }
  where
    org = OrganizationKey importOrgId
    (kept, dropped) = foldr pick ([], []) accounts
    pick a (k, d)
      | maType a /= "mercury" = (k, Issue (maName a) ("account type '" <> maType a <> "' is not a Mercury deposit account") : d)
      | maStatus a `elem` ["deleted", "archived"] = (k, Issue (maName a) ("account is " <> maStatus a) : d)
      | otherwise = (a : k, d)
    accountSkips = dropped
    keptIds = Set.fromList (map maId kept)
    (usable, txnSkips) = foldr pickTxn ([], []) txns
    pickTxn t (u, s)
      | not (mtAccountId t `Set.member` keptIds) = (u, Issue (mtId t) "belongs to an account that was not imported" : s)
      | T.null (T.strip (mtCounterpartyId t)) = (u, Issue (mtId t) "has no counterparty id" : s)
      | otherwise = (t : u, s)
    notes =
      [ Issue "partner bank" "Mercury's API does not say which partner bank holds an account. Imported accounts are attributed to 'unattributed', so incident impact is not computed for them."
      , Issue "obligations" "Bills and payroll runs are not in the transactions API, so duplicate checks on imported data use recipient, amount, timing and memo references only."
      ]
        <> [ Issue (mtId t) ("kind '" <> mtKind t <> "' is not in the documented enum; imported with rail '" <> rail t <> "'")
           | t <- usable, mtKind t `notElem` documentedKinds
           ]
        <> [ Issue (mtId t) "has foreign-exchange details; imported at its USD amount"
           | t <- usable, mtForeignExchange t
           ]
    rail t = deriveRail (mtKind t) (mtDetails t)
    toAccount a =
      Account org (maybe (maName a) id (maNickname a)) (T.toLower (maKind a)) (maLast4 a) (PartnerBankKey unattributedBank) (opening a)
    settledFor aid = sum [mtAmount t | t <- usable, mtAccountId t == aid, mtStatus t == "sent"]
    pendingDebitsFor aid = sum [mtAmount t | t <- usable, mtAccountId t == aid, mtStatus t == "pending", mtAmount t < 0]
    opening a = maCurrent a - settledFor (maId a)
    reconcile a =
      Reconciliation
        { rcAccount = if maLast4 a `T.isInfixOf` maName a then maName a else maName a <> " ••" <> maLast4 a
        , rcMercuryCurrent = maCurrent a
        , rcMercuryAvailable = maAvailable a
        , rcDerivedOpening = opening a
        , rcContinuityAvailable = maCurrent a + pendingDebitsFor (maId a)
        }
    counterparties =
      [ (cid, Counterparty org name "imported" Nothing Nothing)
      | cid <- nub (map mtCounterpartyId usable)
      , let name = maybe cid displayName (listToMaybe [t | t <- usable, mtCounterpartyId t == cid])
      ]
    displayName t = maybe (mtCounterpartyName t) id (mtCounterpartyNickname t)
    toTxn t =
      Txn
        { txnOrgId = org
        , txnAccountId = AccountKey (mtAccountId t)
        , txnCounterpartyId = Just (CounterpartyKey (mtCounterpartyId t))
        , txnCounterpartyName = displayName t
        , txnAmountCents = mtAmount t
        , txnKind = mtKind t
        , txnRail = rail t
        , txnStatus = mtStatus t
        , txnCreatedAt = mtCreatedAt t
        , txnPostedAt = mtPostedAt t
        , txnEstimatedDeliveryDate = Just (mtEstimatedDelivery t)
        , txnFailedAt = mtFailedAt t
        , txnReasonForFailure = mtReasonForFailure t
        , txnBankDescription = mtBankDescription t
        , txnExternalMemo = mtExternalMemo t
        , txnNote = mtNote t
        , txnTrackingNumber = mtTrackingNumber t
        , txnObligationId = Nothing
        , txnInitiatedBy = if mtKind t == "exogenousWireDrawdown" then "counterparty" else "customer"
        , txnResourceVersion = 1
        , txnFieldVersions = JSONB mempty
        , txnSource = importSource
        }

-- | Replace any previous import with this plan, in the caller's transaction.
apply :: UTCTime -> Text -> Plan -> DB Int
apply importedAt sourceUrl p = do
  let org = OrganizationKey importOrgId
  -- Clear the previous import (derived rows first, then facts).
  deleteWhere [StatusHistoryOrgId ==. org]
  deleteWhere [IncidentImpactOrgId ==. org]
  deleteWhere [RecoveryTaskOrgId ==. org]
  deleteWhere [DuplicateCaseOrgId ==. org]
  deleteWhere [TxnOrgId ==. org]
  deleteWhere [DrawdownAuthorizationOrgId ==. org]
  deleteWhere [ObligationOrgId ==. org]
  deleteWhere [CounterpartyOrgId ==. org]
  deleteWhere [AccountOrgId ==. org]
  deleteWhere [AppUserOrgId ==. Just org]
  delete org
  repsert (PartnerBankKey unattributedBank) (PartnerBank "Not exposed by Mercury's API")
  insertKey org $
    Organization
      (planOrgName p <> " (Mercury sandbox)")
      "Imported from the Mercury sandbox"
      ("Read-only import from " <> sourceUrl <> " at " <> T.pack (show importedAt) <> ".")
  insertKey (AppUserKey importUserId) (AppUser (Just org) "Sandbox Viewer" "sandbox-viewer@mercury-sandbox.example" "admin" "Imported data reviewer")
  forM_ (planAccounts p) $ \(k, a) -> insertKey (AccountKey k) a
  forM_ (planCounterparties p) $ \(k, c) -> insertKey (CounterpartyKey k) c
  forM_ (sortOn (txnCreatedAt . snd) (planTxns p)) $ \(k, t) -> do
    insertKey (TxnKey k) t
    insert_ (StatusHistory (TxnKey k) org Nothing (txnStatus t) 1 (txnCreatedAt t) Nothing)
  Audit.record
    (Audit.entry "continuity-sandbox" "system" (Just importOrgId) "sandbox.imported" "organization" importOrgId
      ("Imported " <> T.pack (show (length (planTxns p))) <> " transactions and " <> T.pack (show (length (planAccounts p))) <> " accounts from the Mercury sandbox (read-only)."))
      { Audit.eAfter = Just (object ["accounts" .= length (planAccounts p), "transactions" .= length (planTxns p), "skipped" .= length (planSkipped p)])
      }
  recomputeOrg org
  pure (length (planTxns p))
