-- | Ingestion of Mercury-format events (webhooks, or the Events API when polling).
--
-- Mercury documents webhook delivery as /at-least-once/ with no ordering
-- guarantee. Each event carries @resourceVersion@ (1, then +1 per update) and
-- a JSON Merge Patch (RFC 7396) of the changed fields. This module turns that
-- stream into correct state:
--
-- * __Duplicate delivery__: the inbox's primary key is the event id, so a
--   redelivered event is acknowledged and counted, never re-applied. This is
--   /not/ duplicate-payment detection (see "Continuity.Domain.Duplicates").
-- * __Out-of-order delivery__: each field remembers the version that last
--   wrote it, and a patch applies field by field, only where it is newer. An
--   older event arriving late still fills in fields no newer event touched,
--   and never overwrites fresher values.
-- * __Update before create__: deferred, then replayed when the create lands.
-- * __Gaps__: a status change that looks illegal /and/ skips versions is
--   deferred until the missing versions arrive, since they may hold the
--   intermediate status. An illegal transition with no gap is quarantined for
--   an operator instead of rewriting history.
module Continuity.Events
  ( MercuryEvent (..)
  , IngestResult (..)
  , SignatureError (..)
  , sign
  , verifySignature
  , ingest
  , deriveRail
  ) where

import Continuity.App
import Continuity.Audit qualified as Audit
import Continuity.Domain.StateMachine (canTransition, parseStatus)
import Continuity.Json
import Continuity.Model
import Continuity.Money
import Control.Monad (forM, unless, when)
import Control.Monad.IO.Class (liftIO)
import Crypto.Hash.Algorithms (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.Aeson (FromJSON (..), Value (..), (.:), (.:?), (.=))
import Data.Aeson qualified as A
import Data.Aeson.Key qualified as K
import Data.Aeson.KeyMap qualified as KM
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteArray (constEq)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (UTCTime)
import Data.Time.Clock.POSIX (getPOSIXTime)
import Database.Persist
import Text.Read (readMaybe)

data MercuryEvent = MercuryEvent
  { evId :: Text
  , evResourceType :: Text
  , evResourceId :: Text
  , evOperation :: Text -- ^ create | update | delete
  , evVersion :: Int
  , evOccurredAt :: UTCTime
  , evPatch :: A.Object
  }

instance FromJSON MercuryEvent where
  parseJSON = A.withObject "MercuryEvent" $ \o -> do
    evId <- o .: "id"
    evResourceType <- o .: "resourceType"
    evResourceId <- o .: "resourceId"
    evOperation <- o .: "operationType"
    unless (evOperation `elem` ["create", "update", "delete"]) (fail "invalid operationType")
    evVersion <- o .: "resourceVersion"
    when (evVersion < 1) (fail "resourceVersion must be >= 1")
    when (T.null evId || T.length evId > 64 || T.null evResourceId) (fail "invalid id")
    evOccurredAt <- o .: "occurredAt"
    evPatch <- o .: "mergePatch"
    _ <- (o .:? "previousValues" :: Parser (Maybe Value))
    pure MercuryEvent {..}

data IngestResult = IngestResult
  { irEventId :: Text
  , irOutcome :: Text -- ^ applied | partially_applied | stale | deferred | quarantined | duplicate_delivery | ignored
  , irDetail :: Text
  , irOrgId :: Maybe Text
  , irReplayed :: [Text]
  }
  deriving stock (Show)

newtype SignatureError = SignatureError Text
  deriving stock (Show)

-- Signatures ---------------------------------------------------------------

toleranceSeconds :: Integer
toleranceSeconds = 300 -- Mercury: reject timestamps older than 5 minutes

hmacHex :: Text -> ByteString -> ByteString
hmacHex secret msg = BC.pack (show (hmacGetDigest (hmac (encodeUtf8 secret) msg :: HMAC SHA256)))

-- | A @Mercury-Signature@ header value: @t=<unix>,v1=<hex HMAC-SHA256("t." <> body)>@.
sign :: Text -> Integer -> ByteString -> Text
sign secret ts body =
  "t=" <> T.pack (show ts) <> ",v1=" <> T.pack (BC.unpack (hmacHex secret (BC.pack (show ts) <> "." <> body)))

verifySignature :: Text -> Integer -> ByteString -> Maybe Text -> Either SignatureError ()
verifySignature _ _ _ Nothing = Left (SignatureError "missing Mercury-Signature header")
verifySignature secret nowSecs body (Just header) = do
  let parts = [(k, T.drop 1 v) | p <- T.splitOn "," header, let (k, v) = T.breakOn "=" p]
  ts <- maybe (Left (SignatureError "malformed signature header")) Right (lookup "t" parts >>= readMaybe . T.unpack)
  provided <- maybe (Left (SignatureError "malformed signature header")) Right (lookup "v1" parts)
  when (abs (nowSecs - ts) > toleranceSeconds) (Left (SignatureError "signature timestamp outside tolerance"))
  let expected = hmacHex secret (BC.pack (show ts) <> "." <> body)
  unless (constEq expected (encodeUtf8 provided)) (Left (SignatureError "signature mismatch"))

-- Field mapping ------------------------------------------------------------

timeValue :: Value -> Either Text (Maybe UTCTime)
timeValue Null = Right Nothing
timeValue v = either (Left . T.pack) (Right . Just) (parseEither parseJSON v)

textValue :: Value -> Either Text (Maybe Text)
textValue Null = Right Nothing
textValue (String s) = Right (Just s)
textValue _ = Left "expected string"

-- | Mercury fields Continuity tracks, and how to write each onto a row.
patchable :: [(Text, Value -> Txn -> Either Text Txn)]
patchable =
  [ ("amount", \v t -> case v of
      Number n -> either (Left . T.pack . show) (\c -> Right t {txnAmountCents = c}) (dollarsToCents n)
      _ -> Left "amount must be a number")
  , ("status", \v t -> case v of
      String s | Just _ <- parseStatus s -> Right t {txnStatus = s}
      _ -> Left "unknown status")
  , ("postedAt", \v t -> (\x -> t {txnPostedAt = x}) <$> timeValue v)
  , ("estimatedDeliveryDate", \v t -> (\x -> t {txnEstimatedDeliveryDate = x}) <$> timeValue v)
  , ("failedAt", \v t -> (\x -> t {txnFailedAt = x}) <$> timeValue v)
  , ("reasonForFailure", \v t -> (\x -> t {txnReasonForFailure = x}) <$> textValue v)
  , ("bankDescription", \v t -> (\x -> t {txnBankDescription = x}) <$> textValue v)
  , ("externalMemo", \v t -> (\x -> t {txnExternalMemo = x}) <$> textValue v)
  , ("note", \v t -> (\x -> t {txnNote = x}) <$> textValue v)
  ]

-- | Map Mercury @kind@ + @details@ to a payment rail.
deriveRail :: Text -> A.Object -> Text
deriveRail kind details
  | kind == "exogenousWireDrawdown" = "wire_drawdown"
  | kind == "incomingDomesticWire" = "domestic_wire"
  | kind == "incomingInternationalWire" = "international_wire"
  | kind `elem` ["internalTransfer", "treasuryTransfer"] = "internal"
  | any (`T.isPrefixOf` kind) ["debitCard", "creditCard", "cardInternational"] = "card"
  | kind == "checkDeposit" = "check"
  | has "internationalWireRoutingInfo" = "international_wire"
  | has "domesticWireRoutingInfo" = "domestic_wire"
  | has "electronicRoutingInfo" = "ach"
  | has "address" = "check"
  | otherwise = "ach"
  where
    has k = case KM.lookup k details of
      Just Null -> False
      Just _ -> True
      Nothing -> False

-- Ingestion ----------------------------------------------------------------

-- | Verify, record and apply one delivery, all inside the caller's transaction.
-- Throws 'AppError' 401 on a bad signature and 400 on a malformed payload.
ingest :: Text -> Bool -> ByteString -> Maybe Text -> DB IngestResult
ingest secret verify body sigHeader = do
  when verify $ do
    nowSecs <- liftIO (floor <$> getPOSIXTime)
    case verifySignature secret nowSecs body sigHeader of
      Left (SignatureError e) -> throwApp 401 e
      Right () -> pure ()
  raw <- either (badRequest . T.pack) pure (A.eitherDecodeStrict body :: Either String Value)
  ev <- either (badRequest . T.pack) pure (parseEither parseJSON raw)
  existing <- get (WebhookEventKey (evId ev))
  case existing of
    Just prior -> do
      update (WebhookEventKey (evId ev)) [WebhookEventDeliveryCount +=. 1]
      pure
        IngestResult
          { irEventId = evId ev
          , irOutcome = "duplicate_delivery"
          , irDetail =
              "Already received (delivery #" <> T.pack (show (webhookEventDeliveryCount prior + 1))
                <> "); original outcome '" <> webhookEventOutcome prior <> "'. Not re-applied."
          , irOrgId = webhookEventOrgId prior
          , irReplayed = []
          }
    Nothing -> do
      now <- getNow
      insertKey
        (WebhookEventKey (evId ev))
        (WebhookEvent (evResourceType ev) (evResourceId ev) (evOperation ev) (evVersion ev) (evOccurredAt ev) raw now 1 "pending" "" Nothing)
      result <- applyEvent ev
      replayed <-
        if irOutcome result `elem` ["applied", "partially_applied"]
          then replayDeferred (evResourceId ev)
          else pure []
      pure result {irReplayed = replayed}

finish :: MercuryEvent -> Text -> Text -> Maybe Text -> DB IngestResult
finish ev outcome detail org = do
  update
    (WebhookEventKey (evId ev))
    [WebhookEventOutcome =. outcome, WebhookEventOutcomeDetail =. detail, WebhookEventOrgId =. org]
  pure (IngestResult (evId ev) outcome detail org [])

applyEvent :: MercuryEvent -> DB IngestResult
applyEvent ev
  | evResourceType ev /= "transaction" =
      finish ev "ignored" ("resourceType '" <> evResourceType ev <> "' is not used by Continuity.") Nothing
  | otherwise = do
      let key = TxnKey (evResourceId ev)
      mtxn <- get key
      case (evOperation ev, mtxn) of
        ("create", Just t) ->
          finish ev "stale" "Transaction already known (from sync or an earlier create)." (Just (orgText t))
        ("create", Nothing) -> createTxn ev
        ("delete", _) -> finish ev "ignored" "Transaction deletes are not expected; kept for review." (orgText <$> mtxn)
        (_, Nothing) -> finish ev "deferred" "Update arrived before the transaction's create event; will replay." Nothing
        (_, Just t) -> updateTxn ev t
  where
    orgText t = unOrganizationKey (txnOrgId t)

updateTxn :: MercuryEvent -> Txn -> DB IngestResult
updateTxn ev t = do
  let org = Just (unOrganizationKey (txnOrgId t))
      JSONB versions = txnFieldVersions t
      v = evVersion ev
      tracked = [(k, val) | (key, val) <- KM.toList (evPatch ev), let k = K.toText key, k `elem` map fst patchable]
      newer = [(k, val) | (k, val) <- tracked, v > Map.findWithDefault 0 k versions]
      skipped = [k | (k, _) <- tracked, k `notElem` map fst newer]
      newStatus = case lookup "status" newer of
        Just (String s) -> Just s
        _ -> Nothing
  if null newer
    then finish ev "stale" ("Every field is already at a newer version than v" <> tshow v <> ".") org
    else case newStatus of
      Just s
        | not (legal (txnStatus t) s) ->
            if v > txnResourceVersion t + 1
              then
                finish ev "deferred"
                  ( "Status " <> txnStatus t <> " -> " <> s <> " skips v" <> tshow (txnResourceVersion t + 1) <> "-v"
                      <> tshow (v - 1) <> "; waiting for them."
                  )
                  org
              else do
                Audit.record (Audit.entry "mercury-webhook" "webhook" org "transaction.transition_quarantined" "transaction" (evResourceId ev)
                  ("Illegal transition " <> txnStatus t <> " -> " <> s <> " held for review"))
                finish ev "quarantined" ("Illegal status transition " <> txnStatus t <> " -> " <> s <> ".") org
      _ -> case foldr (\(k, val) acc -> acc >>= applyField k val) (Right t) newer of
        Left err -> finish ev "quarantined" ("Invalid value: " <> err) org
        Right t' -> do
          let versions' = foldr (\(k, _) m -> Map.insert k v m) versions newer
              t'' = t' {txnFieldVersions = JSONB versions', txnResourceVersion = max (txnResourceVersion t) v}
          replace (TxnKey (evResourceId ev)) t''
          when (txnStatus t'' /= txnStatus t) $ do
            insert_ (StatusHistory (TxnKey (evResourceId ev)) (txnOrgId t) (Just (txnStatus t)) (txnStatus t'') v (evOccurredAt ev) (Just (evId ev)))
            Audit.record
              (Audit.entry "mercury-webhook" "webhook" org "transaction.status_changed" "transaction" (evResourceId ev)
                (txnCounterpartyName t <> ": " <> txnStatus t <> " -> " <> txnStatus t''))
                { Audit.eBefore = Just (A.object ["status" .= txnStatus t])
                , Audit.eAfter = Just (A.object ["status" .= txnStatus t''])
                }
          let applied = T.intercalate ", " (map fst newer)
          if null skipped
            then finish ev "applied" ("Applied " <> applied <> " at v" <> tshow v <> ".") org
            else
              finish ev "partially_applied"
                ("Applied " <> applied <> "; skipped " <> T.intercalate ", " skipped <> " (newer values already held).")
                org
  where
    legal from to = case (parseStatus from, parseStatus to) of
      (Just a, Just b) -> canTransition a b
      _ -> False
    applyField k val t0 = case lookup k patchable of
      Just f -> either (\e -> Left (k <> ": " <> e)) Right (f val t0)
      Nothing -> Right t0

createTxn :: MercuryEvent -> DB IngestResult
createTxn ev = do
  let p = evPatch ev
      str k = case KM.lookup k p of
        Just (String s) -> Just s
        _ -> Nothing
  case str "accountId" of
    Nothing -> finish ev "quarantined" "Create payload has no accountId." Nothing
    Just accountId -> do
      macct <- get (AccountKey accountId)
      case macct of
        Nothing -> finish ev "quarantined" ("Unknown accountId " <> accountId <> ".") Nothing
        Just acct -> do
          let org = accountOrgId acct
              kind = fromMaybe "other" (str "kind")
              details = case KM.lookup "details" p of
                Just (Object o) -> o
                _ -> KM.empty
              base =
                Txn
                  { txnOrgId = org
                  , txnAccountId = AccountKey accountId
                  , txnCounterpartyId = CounterpartyKey <$> str "counterpartyId"
                  , txnCounterpartyName = fromMaybe "Unknown" (str "counterpartyName")
                  , txnAmountCents = 0
                  , txnKind = kind
                  , txnRail = deriveRail kind details
                  , txnStatus = "pending"
                  , txnCreatedAt = evOccurredAt ev
                  , txnPostedAt = Nothing
                  , txnEstimatedDeliveryDate = Nothing
                  , txnFailedAt = Nothing
                  , txnReasonForFailure = Nothing
                  , txnBankDescription = Nothing
                  , txnExternalMemo = Nothing
                  , txnNote = Nothing
                  , txnTrackingNumber = str "trackingNumber"
                  , txnObligationId = Nothing
                  , txnInitiatedBy = if kind == "exogenousWireDrawdown" then "provider" else "customer"
                  , txnResourceVersion = evVersion ev
                  , txnFieldVersions = JSONB (Map.fromList [(k, evVersion ev) | (k, _) <- patchable])
                  , txnSource = "simulation"
                  }
              createdAt = case KM.lookup "createdAt" p of
                Just v | Right (Just at) <- timeValue v -> at
                _ -> evOccurredAt ev
              fields = [(K.toText k, v) | (k, v) <- KM.toList p, K.toText k `elem` map fst patchable]
              built = foldr (\(k, v) acc -> acc >>= \t -> maybe (Right t) (\f -> f v t) (lookup k patchable)) (Right base {txnCreatedAt = createdAt}) fields
          case built of
            Left err -> finish ev "quarantined" ("Invalid create payload: " <> err) (Just (unOrganizationKey org))
            Right t -> do
              insertKey (TxnKey (evResourceId ev)) t
              insert_ (StatusHistory (TxnKey (evResourceId ev)) org Nothing (txnStatus t) (evVersion ev) (evOccurredAt ev) (Just (evId ev)))
              Audit.record
                (Audit.entry "mercury-webhook" "webhook" (Just (unOrganizationKey org)) "transaction.created" "transaction" (evResourceId ev)
                  (txnCounterpartyName t <> " " <> formatUsd (txnAmountCents t) <> " (" <> txnStatus t <> ")"))
              finish ev "applied" "Transaction created." (Just (unOrganizationKey org))

-- | Re-apply deferred events for a resource, oldest version first, until no progress.
replayDeferred :: Text -> DB [Text]
replayDeferred rid = loop []
  where
    loop acc = do
      deferred <- selectList [WebhookEventResourceId ==. rid, WebhookEventOutcome ==. "deferred"] [Asc WebhookEventResourceVersion]
      results <- forM deferred $ \(Entity k e) ->
        case parseEither parseJSON (webhookEventPayload e) of
          Left _ -> pure Nothing
          Right ev -> do
            r <- applyEvent ev
            if irOutcome r == "deferred"
              then pure Nothing
              else do
                update k [WebhookEventOutcomeDetail =. ("[replayed] " <> irDetail r)]
                pure (Just (unWebhookEventKey k))
      let progressed = [x | Just x <- results]
      if null progressed then pure acc else loop (acc ++ progressed)

tshow :: Show a => a -> Text
tshow = T.pack . show
