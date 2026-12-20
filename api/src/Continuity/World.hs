-- | Per-visitor isolation for the public demo.
--
-- Each visitor gets a /world/: a private PostgreSQL schema holding the full
-- table set, seeded with the synthetic customers. Every request runs inside one
-- transaction that first sets @search_path@ to the visitor's schema
-- (@SET LOCAL@, so it ends with the transaction and is safe behind a
-- transaction-mode pooler). Domain code is unchanged: it never names a schema.
--
-- * World ids are 128-bit random values issued by the server, never chosen by
--   the client, and are validated before being used in an identifier.
-- * A registry table in @public@ records each world's last use. Creating a world
--   first evicts idle worlds and, past a cap, the least recently used, so the
--   database cannot grow without bound.
-- * Registry timestamps use the database clock. This is infrastructure, not
--   domain time: the simulated clock lives inside each world.
module Continuity.World
  ( WorldId
  , worldText
  , parseWorldId
  , newWorldId
  , WorldConfig (..)
  , defaultWorldConfig
  , ensureRegistry
  , createWorld
  , enterWorld
  , worldCount
  ) where

import Continuity.App
import Continuity.Simulation.Seed (isWorldName, resetDatabase)
import Control.Monad (forM_)
import Control.Monad.IO.Class (liftIO)
import Crypto.Random (getRandomBytes)
import Data.ByteArray.Encoding (Base (Base16), convertToBase)
import Data.ByteString (ByteString)
import Data.List (nub)
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf8)
import Database.Persist (toPersistValue)
import Database.Persist.Sql (Single (..), rawExecute, rawSql)

-- | 32 lowercase hex characters.
newtype WorldId = WorldId Text
  deriving stock (Eq, Show)

worldText :: WorldId -> Text
worldText (WorldId t) = t

parseWorldId :: Text -> Maybe WorldId
parseWorldId t
  | isWorldName ("w_" <> t) = Just (WorldId t)
  | otherwise = Nothing

-- | A fresh id from the system CSPRNG.
newWorldId :: IO WorldId
newWorldId = do
  bytes <- getRandomBytes 16 :: IO ByteString
  pure (WorldId (decodeUtf8 (convertToBase Base16 bytes)))

-- | Safe to interpolate: built only from a validated id.
schema :: WorldId -> Text
schema (WorldId t) = "w_" <> t

data WorldConfig = WorldConfig
  { wcMaxWorlds :: Int
  -- ^ hard cap on live worlds; the least recently used is evicted beyond it
  , wcIdleMinutes :: Int
  -- ^ a world unused for this long is dropped at the next creation
  }

defaultWorldConfig :: WorldConfig
defaultWorldConfig = WorldConfig {wcMaxWorlds = 150, wcIdleMinutes = 120}

ensureRegistry :: DB ()
ensureRegistry =
  rawExecute
    "CREATE TABLE IF NOT EXISTS public.demo_world (\
    \ id text PRIMARY KEY,\
    \ created_at timestamptz NOT NULL DEFAULT now(),\
    \ last_seen_at timestamptz NOT NULL DEFAULT now())"
    []

worldCount :: DB Int
worldCount = do
  [Single n] <- rawSql "SELECT count(*)::int FROM public.demo_world" []
  pure n

-- | Evict, then create and seed a new world. Serialized with other creations.
createWorld :: WorldConfig -> DB WorldId
createWorld cfg = do
  _ <- rawSql "SELECT pg_advisory_xact_lock(hashtext('continuity:worlds'))::text" [] :: DB [Single Text]
  evict cfg
  w <- liftIO newWorldId
  rawExecute "INSERT INTO public.demo_world (id) VALUES (?)" [toPersistValue (worldText w)]
  rawExecute ("CREATE SCHEMA " <> schema w) []
  rawExecute ("SET LOCAL search_path TO " <> schema w) []
  resetDatabase
  pure w

evict :: WorldConfig -> DB ()
evict cfg = do
  idle <-
    rawSql
      "SELECT id FROM public.demo_world WHERE last_seen_at < now() - make_interval(mins => ?)"
      [toPersistValue (wcIdleMinutes cfg)]
  -- Leave room for the world about to be created.
  excess <-
    rawSql
      "SELECT id FROM public.demo_world ORDER BY last_seen_at DESC OFFSET ?"
      [toPersistValue (max 0 (wcMaxWorlds cfg - 1))]
  forM_ (nub [w | Single t <- idle ++ excess, Just w <- [parseWorldId t]]) $ \w -> do
    -- Deleting the row waits for requests holding it (see 'enterWorld'), so a
    -- world is never dropped under a request that already entered it.
    rawExecute "DELETE FROM public.demo_world WHERE id = ?" [toPersistValue (worldText w)]
    rawExecute ("DROP SCHEMA IF EXISTS " <> schema w <> " CASCADE") []

-- | Point this transaction at the world's schema. False if the world doesn't
-- exist (never created, or evicted): the client should ask for a new one.
enterWorld :: WorldId -> DB Bool
enterWorld w = do
  found <-
    rawSql "SELECT id FROM public.demo_world WHERE id = ? FOR KEY SHARE" [toPersistValue (worldText w)] :: DB [Single Text]
  case found of
    [] -> pure False
    _ -> do
      rawExecute
        "UPDATE public.demo_world SET last_seen_at = now() WHERE id = ? AND last_seen_at < now() - interval '1 minute'"
        [toPersistValue (worldText w)]
      rawExecute ("SET LOCAL search_path TO " <> schema w) []
      pure True
