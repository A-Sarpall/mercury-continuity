-- | Validated decoders for Mercury's public API responses (read-only subset).
--
-- Schemas follow https://docs.mercury.com/reference/getaccounts and
-- https://docs.mercury.com/reference/listtransactions (fetched 2026-12-20).
-- Decoding is strict where correctness matters:
--
-- * money must be a whole number of cents (@multipleOf: 0.01@), converted
--   exactly with 'dollarsToCents', never through floating point;
-- * transaction status must be one of Mercury's six documented statuses;
-- * account status and type must be documented values;
-- * every field Mercury marks @required@ that Continuity uses must be present.
--
-- Fields Continuity does not use (GL allocations, attachments, receipts,
-- dashboard links) are ignored rather than modelled. Full account numbers are
-- never retained: only the last four digits.
module Continuity.Mercury.Types
  ( MAccount (..)
  , MTransaction (..)
  , Paged (..)
  , parsePaged
  , documentedKinds
  ) where

import Continuity.Domain.StateMachine (parseStatus)
import Continuity.Money
import Control.Monad (unless, when)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Scientific (Scientific)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime)

data MAccount = MAccount
  { maId :: Text
  , maName :: Text
  , maNickname :: Maybe Text
  , maKind :: Text
  , maStatus :: Text
  , maType :: Text
  , maLast4 :: Text
  , maLegalBusinessName :: Text
  , maCurrent :: Cents
  , maAvailable :: Cents
  , maCreatedAt :: UTCTime
  }
  deriving stock (Eq, Show)

instance FromJSON MAccount where
  parseJSON = withObject "Account" $ \o -> do
    status <- o .: "status"
    oneOf "account status" ["active", "deleted", "pending", "archived"] status
    ty <- o .: "type"
    oneOf "account type" ["mercury", "external", "recipient"] ty
    number <- o .: "accountNumber"
    when (T.length number < 4) (fail "accountNumber is shorter than four digits")
    MAccount
      <$> (o .: "id" >>= nonEmpty "id")
      <*> o .: "name"
      <*> o .:? "nickname"
      <*> o .: "kind"
      <*> pure status
      <*> pure ty
      <*> pure (T.takeEnd 4 number)
      <*> o .: "legalBusinessName"
      <*> cents o "currentBalance"
      <*> cents o "availableBalance"
      <*> o .: "createdAt"

data MTransaction = MTransaction
  { mtId :: Text
  , mtAccountId :: Text
  , mtAmount :: Cents -- ^ signed: negative is money out, as in Mercury's API
  , mtStatus :: Text
  , mtKind :: Text
  , mtCounterpartyId :: Text
  , mtCounterpartyName :: Text
  , mtCounterpartyNickname :: Maybe Text
  , mtCreatedAt :: UTCTime
  , mtPostedAt :: Maybe UTCTime
  , mtEstimatedDelivery :: UTCTime
  , mtFailedAt :: Maybe UTCTime
  , mtReasonForFailure :: Maybe Text
  , mtBankDescription :: Maybe Text
  , mtExternalMemo :: Maybe Text
  , mtNote :: Maybe Text
  , mtTrackingNumber :: Maybe Text
  , mtDetails :: Object -- ^ payment-method data (routing info), used only to derive the rail
  , mtForeignExchange :: Bool -- ^ 'currencyExchangeInfo' was present
  }
  deriving stock (Eq, Show)

instance FromJSON MTransaction where
  parseJSON = withObject "Transaction" $ \o -> do
    status <- o .: "status"
    case parseStatus status of
      Nothing -> fail ("unknown transaction status " <> show status)
      Just _ -> pure ()
    details <- o .:? "details" .!= Nothing
    fx <- o .:? "currencyExchangeInfo" :: Parser (Maybe Value)
    MTransaction
      <$> (o .: "id" >>= nonEmpty "id")
      <*> (o .: "accountId" >>= nonEmpty "accountId")
      <*> cents o "amount"
      <*> pure status
      <*> o .: "kind"
      <*> o .: "counterpartyId"
      <*> o .: "counterpartyName"
      <*> o .:? "counterpartyNickname"
      <*> o .: "createdAt"
      <*> o .:? "postedAt"
      <*> o .: "estimatedDeliveryDate"
      <*> o .:? "failedAt"
      <*> o .:? "reasonForFailure"
      <*> o .:? "bankDescription"
      <*> o .:? "externalMemo"
      <*> o .:? "note"
      <*> o .:? "trackingNumber"
      <*> pure (maybe mempty id details)
      <*> pure (maybe False (/= Null) fx)

-- | One page of a cursor-paginated list: @{ "<key>": [...], "page": { "nextPage": id? } }@.
data Paged a = Paged {pageItems :: [a], pageNext :: Maybe Text}
  deriving stock (Eq, Show)

parsePaged :: FromJSON a => Key -> Value -> Parser (Paged a)
parsePaged key = withObject "PaginatedResponse" $ \o -> do
  items <- o .: key
  page <- o .: "page"
  next <- page .:? "nextPage"
  pure (Paged items next)

-- | The transaction kinds documented in the API reference. Others are accepted
-- (the enum may grow) but reported in the import summary.
documentedKinds :: [Text]
documentedKinds =
  [ "externalTransfer", "internalTransfer", "outgoingPayment", "creditCardCredit", "creditCardTransaction"
  , "debitCardCredit", "debitCardTransaction", "cardInternationalTransactionFee", "cardInternationalTransactionFeeRebate"
  , "cardInternationalTransactionFeeReversal", "cardInternationalTransactionFeeRebateReversal", "incomingDomesticWire"
  , "checkDeposit", "incomingInternationalWire", "treasuryTransfer", "currencyCloudReturn", "wireFee"
  , "personalBankingSubscriptionFee", "billingEngineSubscriptionFee", "expenseReimbursement", "exogenousWireDrawdown"
  , "interestPayment", "other"
  ]

-- Helpers --------------------------------------------------------------------

cents :: Object -> Key -> Parser Cents
cents o k = do
  s <- o .: k :: Parser Scientific
  either (\e -> fail ("field " <> show k <> ": " <> show e)) pure (dollarsToCents s)

oneOf :: String -> [Text] -> Text -> Parser ()
oneOf what allowed v = unless (v `elem` allowed) (fail ("unknown " <> what <> " " <> show v))

nonEmpty :: String -> Text -> Parser Text
nonEmpty what v = if T.null (T.strip v) then fail (what <> " is empty") else pure v
