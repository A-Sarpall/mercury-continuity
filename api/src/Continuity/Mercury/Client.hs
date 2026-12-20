-- | A read-only client for the Mercury **sandbox** API.
--
-- Safety properties, each enforced in code rather than by convention:
--
-- * __GET only.__ The single request function hard-codes the GET method and
--   this module exports no way to choose another. There is no code path that
--   can create, update or cancel anything at Mercury.
-- * __Sandbox only.__ 'mkConfig' accepts exactly the sandbox base URL, or a
--   loopback URL for tests. Any URL naming Mercury's production API host is
--   refused. (Mercury also rejects production tokens in the sandbox.)
-- * __The token never leaves this process.__ It is held in 'Token', whose
--   'Show' instance prints @<redacted>@, and it appears in no error message.
--
-- Pagination follows Mercury's cursor scheme (@page.nextPage@ → @start_after@)
-- with a page cap and repeated-cursor detection. 429 and 5xx responses and
-- network failures are retried with exponential backoff (honouring
-- @Retry-After@); other errors are returned as 'ApiError'.
module Continuity.Mercury.Client
  ( Token
  , mkToken
  , SandboxConfig (..)
  , ApiError (..)
  , sandboxBaseUrl
  , mkConfig
  , newManager
  , listAccounts
  , listTransactions
  , describeError
  ) where

import Continuity.Mercury.Types
import Control.Concurrent (threadDelay)
import Control.Exception (SomeException, fromException, try)
import Data.Aeson (FromJSON, Key, eitherDecode)
import Data.Aeson.Types (parseEither)
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8With, encodeUtf8)
import Data.Text.Encoding.Error (lenientDecode)
import Network.HTTP.Client qualified as H
import Network.HTTP.Client.TLS (newTlsManager)
import Network.HTTP.Types (hAccept, hAuthorization, hUserAgent, statusCode)
import Text.Read (readMaybe)

newtype Token = Token Text

instance Show Token where
  show _ = "<redacted>"

mkToken :: Text -> Either ApiError Token
mkToken raw
  | T.null t = Left (ConfigError "MERCURY_SANDBOX_TOKEN is empty.")
  | T.any (`elem` ['\n', '\r']) t = Left (ConfigError "MERCURY_SANDBOX_TOKEN contains a line break.")
  | otherwise = Right (Token t)
  where
    t = T.strip raw

data SandboxConfig = SandboxConfig
  { scBaseUrl :: Text
  , scToken :: Token
  , scPageSize :: Int -- ^ 1..1000 per Mercury's docs
  , scMaxPages :: Int -- ^ hard stop against runaway pagination
  , scMaxRetries :: Int
  , scBaseDelayMicros :: Int -- ^ first backoff step; doubles per retry
  }
  deriving stock (Show)

data ApiError
  = ConfigError Text
  | Unauthorized -- ^ 401: token missing, wrong, or not a sandbox token
  | Forbidden -- ^ 403: token lacks read scope
  | NotFound Text
  | RateLimited -- ^ still 429 after retries
  | ServerError Int -- ^ still 5xx after retries
  | ClientError Int Text
  | BadResponse Text -- ^ the body did not match the documented schema
  | PaginationError Text
  | NetworkError Text
  deriving stock (Eq, Show)

sandboxBaseUrl :: Text
sandboxBaseUrl = "https://api-sandbox.mercury.com/api/v1"

-- | Build a configuration. @Nothing@ means the real sandbox; an override is
-- accepted only for loopback test servers.
mkConfig :: Token -> Maybe Text -> Either ApiError SandboxConfig
mkConfig token override = do
  base <- maybe (Right sandboxBaseUrl) checkOverride override
  pure (SandboxConfig base token 500 50 4 500_000)
  where
    checkOverride u
      | "api.mercury.com" `T.isInfixOf` T.toLower u =
          Left (ConfigError "Refusing to use Mercury's production API. Continuity only ever reads from the sandbox.")
      | T.stripEnd (T.dropWhileEnd (== '/') u) == sandboxBaseUrl = Right sandboxBaseUrl
      | any (`T.isPrefixOf` u) ["http://127.0.0.1:", "http://localhost:"] = Right (T.dropWhileEnd (== '/') u)
      | otherwise = Left (ConfigError ("Base URL must be " <> sandboxBaseUrl <> " (or a loopback test server)."))

newManager :: IO H.Manager
newManager = newTlsManager

listAccounts :: H.Manager -> SandboxConfig -> IO (Either ApiError [MAccount])
listAccounts m cfg = paginate m cfg "/accounts" "accounts"

-- | Every transaction across the organization's accounts (oldest first).
listTransactions :: H.Manager -> SandboxConfig -> IO (Either ApiError [MTransaction])
listTransactions m cfg = paginate m cfg "/transactions" "transactions"

paginate :: FromJSON a => H.Manager -> SandboxConfig -> Text -> Key -> IO (Either ApiError [a])
paginate m cfg path key = go (0 :: Int) Nothing Set.empty []
  where
    go n cursor seen acc
      | n >= scMaxPages cfg = pure (Left (PaginationError ("Stopped after " <> tshow n <> " pages; the list did not end.")))
      | otherwise = do
          let params =
                [("limit", tshow (scPageSize cfg)), ("order", "asc")]
                  <> maybe [] (\c -> [("start_after", c)]) cursor
          r <- getJson m cfg path params
          case r >>= decodePage of
            Left e -> pure (Left e)
            Right (Paged items next) -> case next of
              Nothing -> pure (Right (concat (reverse (items : acc))))
              Just c
                | c `Set.member` seen -> pure (Left (PaginationError ("Cursor " <> c <> " repeated; refusing to loop.")))
                | null items -> pure (Left (PaginationError "Empty page with a next cursor."))
                | otherwise -> go (n + 1) (Just c) (Set.insert c seen) (items : acc)
    decodePage body = case eitherDecode body >>= parseEither (parsePaged key) of
      Left e -> Left (BadResponse (T.pack e))
      Right p -> Right p

-- | The only request this module can make.
getJson :: H.Manager -> SandboxConfig -> Text -> [(Text, Text)] -> IO (Either ApiError BL.ByteString)
getJson m cfg path params = attempt 0
  where
    Token tok = scToken cfg
    url = scBaseUrl cfg <> path
    attempt :: Int -> IO (Either ApiError BL.ByteString)
    attempt n = do
      result <- try $ do
        req0 <- H.parseRequest (T.unpack url)
        let req =
              H.setQueryString [(encodeUtf8 k, Just (encodeUtf8 v)) | (k, v) <- params] $
                req0
                  { H.method = "GET"
                  , H.requestHeaders =
                      [ (hAuthorization, "Bearer " <> encodeUtf8 tok)
                      , (hAccept, "application/json")
                      , (hUserAgent, "continuity-sandbox-reader (independent prototype; read-only)")
                      ]
                  , H.responseTimeout = H.responseTimeoutMicro 30_000_000
                  }
        H.httpLbs req m
      case result of
        Left (e :: SomeException) -> retryOr n (NetworkError (describeException e)) Nothing
        Right resp -> do
          let code = statusCode (H.responseStatus resp)
              body = H.responseBody resp
              retryAfter = lookup "Retry-After" (H.responseHeaders resp) >>= readMaybe . BC.unpack
          if
            | code >= 200 && code < 300 -> pure (Right body)
            | code == 401 -> pure (Left Unauthorized)
            | code == 403 -> pure (Left Forbidden)
            | code == 404 -> pure (Left (NotFound path))
            | code == 429 -> retryOr n RateLimited retryAfter
            | code >= 500 -> retryOr n (ServerError code) retryAfter
            | otherwise -> pure (Left (ClientError code (snippet body)))
    retryOr n err retryAfter
      | n >= scMaxRetries cfg = pure (Left err)
      | otherwise = do
          let backoff = scBaseDelayMicros cfg * (2 ^ n)
              wait = maybe backoff (\s -> min 30_000_000 (s * 1_000_000)) retryAfter
          threadDelay wait
          attempt (n + 1)
    snippet = T.take 300 . decodeUtf8With lenientDecode . BL.toStrict

-- | The useful part of an HTTP exception, without echoing the request (which
-- carries the Authorization header).
describeException :: SomeException -> Text
describeException e = case fromException e of
  Just (H.HttpExceptionRequest _ content) -> T.pack (take 300 (show content))
  Just (H.InvalidUrlException u why) -> "invalid URL " <> T.pack u <> ": " <> T.pack why
  Nothing -> T.pack (take 300 (show e))

describeError :: ApiError -> Text
describeError = \case
  ConfigError t -> t
  Unauthorized -> "Mercury rejected the token (401). Check that it was created in the sandbox dashboard (sandbox.mercury.com), not in production."
  Forbidden -> "The token is not allowed to read this resource (403). Create a read-only sandbox token."
  NotFound p -> "Not found: " <> p
  RateLimited -> "Rate limited by Mercury (429) after several retries. Try again in a minute."
  ServerError c -> "Mercury returned " <> tshow c <> " after several retries."
  ClientError c b -> "Mercury returned " <> tshow c <> ": " <> b
  BadResponse e -> "The response did not match Mercury's documented schema: " <> e
  PaginationError e -> e
  NetworkError e -> "Network error: " <> e

tshow :: Show a => a -> Text
tshow = T.pack . show
