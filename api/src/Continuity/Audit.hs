-- | Append-only audit log. Entries are written in the same transaction as the
-- change they describe, and application code never updates or deletes them.
module Continuity.Audit (Entry (..), entry, record) where

import Continuity.App
import Continuity.Model
import Data.Aeson (Value)
import Data.Text (Text)
import Database.Persist (insert_)

data Entry = Entry
  { eActor :: Text
  , eActorType :: Text -- ^ user | system | webhook | simulator
  , eOrg :: Maybe Text
  , eAction :: Text
  , eEntityType :: Text
  , eEntityId :: Text
  , eSummary :: Text
  , eBefore :: Maybe Value
  , eAfter :: Maybe Value
  }

entry :: Text -> Text -> Maybe Text -> Text -> Text -> Text -> Text -> Entry
entry actor actorType org action entityType entityId summary =
  Entry actor actorType org action entityType entityId summary Nothing Nothing

record :: Entry -> DB ()
record Entry {..} = do
  now <- getNow
  insert_ (AuditLog now eActor eActorType eOrg eAction eEntityType eEntityId eSummary eBefore eAfter)
