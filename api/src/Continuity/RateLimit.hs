-- | In-memory token-bucket rate limiting for the public demo (one API instance).
--
-- Clients are keyed by the first address in @X-Forwarded-For@ (set by the
-- hosting proxy), falling back to the socket address. A client can spoof that
-- header to dodge its own per-client limit, so the per-client buckets are about
-- fairness. The hard backstops are global: a global bucket for world creation,
-- the world cap ("Continuity.World"), and per-world size caps ("Continuity.Actions").
module Continuity.RateLimit
  ( Limiter
  , newLimiter
  , rateLimit
  ) where

import Control.Concurrent.MVar
import Data.ByteString.Char8 qualified as BC
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Time (UTCTime, diffUTCTime, getCurrentTime)
import Network.HTTP.Types (hContentType, methodOptions, methodPost, status429)
import Network.Wai

data Bucket = Bucket {capacity :: Double, perSecond :: Double}

-- | Reads: bursts of a guided step (several queries refetch at once).
reads', writes, worldsPerClient, worldsGlobal :: Bucket
-- Per-client limits are generous because visitors from one office share an address.
reads' = Bucket 480 8
writes = Bucket 60 1
worldsPerClient = Bucket 20 (1 / 30) -- 20 at once, then one every 30 seconds
worldsGlobal = Bucket 60 (1 / 30) -- across all clients: 60 at once, then 2 a minute

data Kind = Read | Write | World | WorldAll
  deriving stock (Eq, Ord, Show)

newtype Limiter = Limiter (MVar (Map (Kind, BC.ByteString) (Double, UTCTime)))

newLimiter :: IO Limiter
newLimiter = Limiter <$> newMVar Map.empty

-- | Take one token; False if the bucket is empty.
take1 :: Limiter -> UTCTime -> Bucket -> (Kind, BC.ByteString) -> IO Bool
take1 (Limiter var) now b key = modifyMVar var $ \m -> do
  let (tokens, at) = Map.findWithDefault (capacity b, now) key m
      refilled = min (capacity b) (tokens + realToFrac (diffUTCTime now at) * perSecond b)
      allowed = refilled >= 1
      m' = Map.insert key (if allowed then refilled - 1 else refilled, now) m
      -- Keep memory bounded: drop clients idle long enough to have refilled.
      pruned = if Map.size m' > 50_000 then Map.filter (\(_, t) -> diffUTCTime now t < 600) m' else m'
  pure (pruned, allowed)

clientKey :: Request -> BC.ByteString
clientKey req = case lookup "X-Forwarded-For" (requestHeaders req) of
  Just xff | first <- BC.strip (BC.takeWhile (/= ',') xff), not (BC.null first) -> first
  _ -> BC.pack (show (remoteHost req))

rateLimit :: Limiter -> Middleware
rateLimit lim app req respond
  | requestMethod req == methodOptions = app req respond
  | otherwise = do
      now <- getCurrentTime
      let who = clientKey req
          isWorld = requestMethod req == methodPost && pathInfo req == ["api", "worlds"]
      ok <-
        if isWorld
          then (&&) <$> take1 lim now worldsPerClient (World, who) <*> take1 lim now worldsGlobal (WorldAll, "")
          else take1 lim now (if requestMethod req == methodPost then writes else reads') (if requestMethod req == methodPost then Write else Read, who)
      if ok
        then app req respond
        else
          respond $
            responseLBS
              status429
              [(hContentType, "application/json"), ("Retry-After", "30")]
              "{\"error\":\"Too many requests. Please wait a moment and try again.\"}"
