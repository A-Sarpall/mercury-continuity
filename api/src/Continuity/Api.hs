{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE TypeOperators #-}

-- | HTTP API (Servant).
--
-- * Each request is one PostgreSQL transaction; an 'AppError' anywhere rolls
--   the whole request back, audit rows included.
-- * Writes take a transaction-scoped advisory lock, so recomputation never
--   races with itself, even across several API instances.
-- * Authentication is a demo persona header (@X-Demo-User@). Authorization
--   (role checks, tenant scoping) is enforced in Actions/Views, never here.
-- * In public-demo mode every visitor has a private world (@X-Demo-World@,
--   issued by @POST /api/worlds@); see "Continuity.World".
module Continuity.Api (app, Env (..), PublicDemo (..)) where

import Continuity.Actions qualified as A
import Continuity.App
import Continuity.Events qualified as Ev
import Continuity.Model
import Continuity.Money
import Continuity.Services (recomputeOrg)
import Continuity.Simulation.Scenario qualified as S
import Continuity.Simulation.Seed qualified as Seed
import Continuity.RateLimit (Limiter, rateLimit)
import Continuity.Views qualified as V
import Continuity.World qualified as W
import Control.Monad (unless)
import Control.Exception (try)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON, Value, encode, object, (.=))
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Pool (Pool)
import Data.Text (Text)
import Data.Time (UTCTime)
import Data.Maybe (isJust)
import Database.Persist (getEntity, toPersistValue)
import Database.Persist.Sql (Single, SqlBackend, rawSql, runSqlPool)
import GHC.Generics (Generic)
import Network.HTTP.Media ((//))
import Network.Wai qualified
import Network.Wai.Middleware.Cors
import Servant

data Env = Env
  { envPool :: Pool SqlBackend
  , envPublic :: Maybe PublicDemo
  -- ^ Nothing: local mode, one shared world in @public@
  }

data PublicDemo = PublicDemo
  { pdWorlds :: W.WorldConfig
  , pdLimiter :: Limiter
  , pdAllowedOrigins :: [BS.ByteString]
  }

-- Raw request bodies (webhook signatures must be checked on the exact bytes) ----

data RawJSON

instance Accept RawJSON where contentType _ = "application" // "json"

instance MimeUnrender RawJSON BS.ByteString where mimeUnrender _ = Right . BL.toStrict

-- Request bodies ---------------------------------------------------------------

data DecisionReq = DecisionReq {decision :: Text, note :: Maybe Text}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

newtype NoteReq = NoteReq {note :: Maybe Text}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

newtype LimitReq = LimitReq {limitCents :: Cents}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

data PaymentReq = PaymentReq
  { accountId :: Text
  , counterpartyId :: Text
  , amountCents :: Cents
  , rail :: Text
  , memo :: Text
  , acknowledgeDuplicates :: Maybe Bool
  }
  deriving stock (Generic)
  deriving anyclass (FromJSON)

data IncidentReq = IncidentReq
  { title :: Text
  , summary :: Text
  , severity :: Text
  , partnerBankIds :: [Text]
  , rails :: [Text]
  , directions :: [Text]
  , windowStart :: UTCTime
  , windowEnd :: Maybe UTCTime
  , firstUpdate :: Maybe Text
  }
  deriving stock (Generic)
  deriving anyclass (FromJSON)

data UpdateReq = UpdateReq {status :: Text, body :: Text, customerAction :: Maybe Text, restoredRails :: Maybe [Text]}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

data ResolveReq = ResolveReq {body :: Text, customerAction :: Maybe Text}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

newtype CancelReq = CancelReq {reason :: Text}
  deriving stock (Generic)
  deriving anyclass (FromJSON)

-- Routes --------------------------------------------------------------------------

type Auth = Header "X-Demo-User" Text

type API =
  "api"
    :> ( "health" :> Get '[JSON] Value
           :<|> "worlds" :> Post '[JSON] Value
           :<|> Header "X-Demo-World" Text :> WorldAPI
       )

-- | Everything that reads or changes a world.
type WorldAPI =
  "session" :> "personas" :> Get '[JSON] Value
    :<|> "session" :> "me" :> Auth :> Get '[JSON] Value
    :<|> "customer" :> Auth :> CustomerAPI
    :<|> "ops" :> Auth :> OpsAPI
    :<|> "simulation" :> SimulationAPI
    :<|> "webhooks" :> "mercury" :> Header "Mercury-Signature" Text :> ReqBody '[RawJSON] BS.ByteString :> Post '[JSON] Value

type CustomerAPI =
  "overview" :> Get '[JSON] Value
    :<|> "incidents" :> Get '[JSON] Value
    :<|> "transactions" :> QueryParam "q" Text :> QueryParam "status" Text :> QueryParam "rail" Text :> QueryParam "impact" Text :> QueryParam "direction" Text :> Get '[JSON] Value
    :<|> "transactions" :> Capture "id" Text :> Get '[JSON] Value
    :<|> "duplicates" :> Get '[JSON] Value
    :<|> "duplicates" :> Capture "id" Text :> "decision" :> ReqBody '[JSON] DecisionReq :> Post '[JSON] Value
    :<|> "recovery" :> Get '[JSON] Value
    :<|> "tasks" :> Capture "id" Text :> "complete" :> ReqBody '[JSON] NoteReq :> Post '[JSON] Value
    :<|> "authorizations" :> Capture "id" Text :> "limit" :> ReqBody '[JSON] LimitReq :> Post '[JSON] Value
    :<|> "payees" :> Get '[JSON] Value
    :<|> "payments" :> "precheck" :> ReqBody '[JSON] PaymentReq :> Post '[JSON] Value
    :<|> "payments" :> ReqBody '[JSON] PaymentReq :> Post '[JSON] Value

type OpsAPI =
  "dashboard" :> Get '[JSON] Value
    :<|> "incidents" :> Get '[JSON] Value
    :<|> "incidents" :> "preview" :> ReqBody '[JSON] IncidentReq :> Post '[JSON] Value
    :<|> "incidents" :> ReqBody '[JSON] IncidentReq :> Post '[JSON] Value
    :<|> "incidents" :> Capture "id" Text :> "updates" :> ReqBody '[JSON] UpdateReq :> Post '[JSON] Value
    :<|> "incidents" :> Capture "id" Text :> "resolve" :> ReqBody '[JSON] ResolveReq :> Post '[JSON] Value
    :<|> "customers" :> Get '[JSON] Value
    :<|> "customers" :> Capture "id" Text :> Get '[JSON] Value
    :<|> "tasks" :> Get '[JSON] Value
    :<|> "tasks" :> Capture "id" Text :> "complete" :> ReqBody '[JSON] NoteReq :> Post '[JSON] Value
    :<|> "transactions" :> Capture "id" Text :> "cancel" :> ReqBody '[JSON] CancelReq :> Post '[JSON] Value
    :<|> "audit" :> QueryParam "org" Text :> QueryParam "entity" Text :> Get '[JSON] Value
    :<|> "events" :> Get '[JSON] Value

type SimulationAPI =
  Get '[JSON] Value
    :<|> "steps" :> Capture "key" Text :> Post '[JSON] Value
    :<|> "reset" :> Post '[JSON] Value

-- Plumbing -----------------------------------------------------------------------

type World = Maybe Text

-- | One transaction, inside the request's world in public mode.
runDb :: Env -> World -> DB a -> Handler a
runDb env world act = runTx env $ case envPublic env of
  Nothing -> act
  Just _ -> do
    w <- maybe (throwApp 400 "Missing or invalid X-Demo-World header. Create a world with POST /api/worlds.") pure (world >>= W.parseWorldId)
    entered <- W.enterWorld w
    unless entered (throwApp 410 "This demo session has expired. A fresh one will be created.")
    act

runTx :: Env -> DB a -> Handler a
runTx env act = do
  r <- liftIO (try (runSqlPool act (envPool env)))
  case r of
    Left (AppError s m) ->
      throwError
        ServerError
          { errHTTPCode = s
          , errReasonPhrase = "error"
          , errBody = encode (object ["error" .= m])
          , errHeaders = [("Content-Type", "application/json")]
          }
    Right x -> pure x

-- | Serialize writes to a world with a transaction-scoped advisory lock
-- (one lock per world in public mode, so visitors never wait on each other).
writeDb :: Env -> World -> DB a -> Handler a
writeDb env world act = runDb env world $ do
  _ <- case (envPublic env, world) of
    (Just _, Just w) -> rawSql "SELECT pg_advisory_xact_lock(hashtext(?))::text" [toPersistValue w] :: DB [Single Text]
    _ -> rawSql "SELECT pg_advisory_xact_lock(7417)::text" [] :: DB [Single Text]
  act

withActor :: Maybe Text -> (A.Actor -> DB a) -> DB a
withActor Nothing _ = throwApp 401 "Choose a demo persona (X-Demo-User header)."
withActor (Just u) k = getEntity (AppUserKey u) >>= maybe (throwApp 401 "Unknown demo persona.") k

ok :: Value
ok = object ["ok" .= True]

server :: Env -> Server API
server env =
  -- No database access: health checks must not keep a scale-to-zero database awake.
  pure (object ["status" .= ("ok" :: Text), "simulation" .= True, "publicDemo" .= isJust (envPublic env)])
    :<|> newWorld
    :<|> worldServer env
  where
    newWorld = case envPublic env of
      Nothing -> throwError err404 {errBody = encode (object ["error" .= ("Worlds exist only in public-demo mode." :: Text)])}
      Just pd -> (\w -> object ["worldId" .= W.worldText w]) <$> runTx env (W.createWorld (pdWorlds pd))

worldServer :: Env -> World -> Server WorldAPI
worldServer env world =
  runDb env world V.personas
    :<|> (\u -> runDb env world (withActor u V.me))
    :<|> customer
    :<|> ops
    :<|> simulation
    :<|> webhook
  where
    r u f = runDb env world (withActor u f)
    w u f = writeDb env world (withActor u f)

    customer u =
      r u V.customerOverview
        :<|> r u V.customerIncidents
        :<|> (\q s rl i d -> r u (\a -> V.customerTransactions a (V.TxnFilter q s rl i d)))
        :<|> (\tid -> r u (`V.customerTransaction` tid))
        :<|> r u V.customerDuplicates
        :<|> (\cid (DecisionReq dcn n) -> w u (\a -> A.decideDuplicate a cid dcn n >> pure ok))
        :<|> r u V.customerRecovery
        :<|> (\tid (NoteReq n) -> w u (\a -> A.completeTask a tid n >> pure ok))
        :<|> (\aid (LimitReq l) -> w u (\a -> A.setAuthorizationLimit a aid l >> pure ok))
        :<|> r u V.customerPayees
        :<|> (\p -> r u (\a -> (\ws -> object ["warnings" .= ws]) <$> A.precheckPayment a (draft p)))
        :<|> (\p -> w u (\a -> (\tid -> object ["transactionId" .= tid]) <$> A.sendPayment a (draft p) (acknowledgeDuplicates p == Just True)))

    draft p = A.PaymentDraft (accountId p) (counterpartyId p) (amountCents p) (rail p) (memo p)

    incidentDraft i = A.IncidentDraft (title i) (summary i) (severity i) (partnerBankIds i) (rails i) (directions i) (windowStart i) (windowEnd i)

    ops u =
      r u V.opsDashboard
        :<|> r u V.opsIncidents
        :<|> (\i -> r u (\a -> A.previewIncident a (incidentDraft i)))
        :<|> (\i -> w u (\a -> (\iid -> object ["id" .= iid]) <$> A.createIncident a (incidentDraft i) (maybe "" id (firstUpdate i)) Nothing))
        :<|> (\iid (UpdateReq st b ca rr) -> w u (\a -> A.publishUpdate a iid st b ca rr >> pure ok))
        :<|> (\iid (ResolveReq b ca) -> w u (\a -> A.resolveIncident a iid b ca >> pure ok))
        :<|> r u V.opsCustomers
        :<|> (\oid -> r u (`V.opsCustomer` oid))
        :<|> r u V.opsTasks
        :<|> (\tid (NoteReq n) -> w u (\a -> A.opsCompleteTask a tid n >> pure ok))
        :<|> (\tid (CancelReq why) -> w u (\a -> A.opsCancelTransaction a tid why >> pure ok))
        :<|> (\o e -> r u (\a -> V.opsAudit a o e))
        :<|> r u V.opsEvents

    simulation =
      runDb env world V.simulationView
        :<|> (\k -> writeDb env world ((\l -> object ["log" .= l]) <$> S.runStep k))
        :<|> writeDb env world (Seed.resetDatabase >> pure ok)

    -- The public demo never needs external deliveries (the simulator ingests in-process).
    webhook _ _ | isJust (envPublic env) = throwError err404
    webhook sig raw =
      writeDb env world $ do
        res <- Ev.ingest A.webhookSecret True raw sig
        mapM_ (recomputeOrg . OrganizationKey) (Ev.irOrgId res)
        pure (object ["eventId" .= Ev.irEventId res, "outcome" .= Ev.irOutcome res, "detail" .= Ev.irDetail res])

app :: Env -> Network.Wai.Application
app env = noStore $ case envPublic env of
  Nothing -> cors (const (Just policy)) api
  Just pd ->
    -- Only the configured frontend origin(s); no cookies or credentials are ever used.
    cors (const (Just policy {corsOrigins = Just (pdAllowedOrigins pd, False)})) (rateLimit (pdLimiter pd) api)
  where
    -- Per-user financial state must never be served from a cache (a cached 410 for
    -- an expired world would otherwise outlive the world that replaced it).
    noStore inner req respond = inner req (respond . Network.Wai.mapResponseHeaders (("Cache-Control", "no-store") :))
    api = serve (Proxy :: Proxy API) (server env)
    policy =
      simpleCorsResourcePolicy
        { corsRequestHeaders = ["Content-Type", "X-Demo-User", "X-Demo-World", "Mercury-Signature"]
        , corsMethods = ["GET", "POST", "OPTIONS"]
        }
