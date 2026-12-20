-- | Typed JSON columns stored as PostgreSQL @jsonb@.
module Continuity.Json (JSONB (..)) where

import Data.Aeson (FromJSON, Result (..), ToJSON, Value, fromJSON, toJSON)
import Data.Proxy (Proxy (..))
import Data.Text qualified as T
import Database.Persist (PersistField (..))
import Database.Persist.Postgresql.JSON ()
import Database.Persist.Sql (PersistFieldSql (..))

newtype JSONB a = JSONB {unJSONB :: a}
  deriving stock (Eq, Show)

instance (ToJSON a, FromJSON a) => PersistField (JSONB a) where
  toPersistValue (JSONB a) = toPersistValue (toJSON a)
  fromPersistValue v = do
    val <- fromPersistValue v :: Either T.Text Value
    case fromJSON val of
      Success a -> Right (JSONB a)
      Error e -> Left (T.pack e)

instance (ToJSON a, FromJSON a) => PersistFieldSql (JSONB a) where
  sqlType _ = sqlType (Proxy :: Proxy Value)
