-- | Application monad and shared plumbing.
--
-- Every request runs as one PostgreSQL transaction ('runSqlPool'). Domain
-- errors are thrown as 'AppError' exceptions, so a failed action rolls back
-- every write it made, audit entries included.
module Continuity.App
  ( DB
  , AppError (..)
  , throwApp
  , notFound
  , forbidden
  , conflict
  , badRequest
  , getNow
  , asUtc
  ) where

import Continuity.Model
import Control.Exception (Exception, throwIO)
import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Data.Time (UTCTime, getCurrentTime)
import Database.Persist.Sql (SqlPersistT, get)

type DB = SqlPersistT IO

data AppError = AppError {errStatus :: Int, errMessage :: Text}
  deriving stock (Show)

instance Exception AppError

throwApp :: Int -> Text -> DB a
throwApp s m = liftIO (throwIO (AppError s m))

-- | Tenancy violations are reported as "not found" so they leak nothing.
notFound, forbidden, conflict, badRequest :: Text -> DB a
notFound = throwApp 404
forbidden = throwApp 403
conflict = throwApp 409
badRequest = throwApp 400

-- | The simulated clock. Domain and simulation code never read the system
-- clock, so the demo and the tests are deterministic.
getNow :: DB UTCTime
getNow = get (SimulationStateKey 1) >>= \case
  Just s -> pure (simulationStateNow s)
  Nothing -> liftIO getCurrentTime

asUtc :: UTCTime -> UTCTime
asUtc = id
