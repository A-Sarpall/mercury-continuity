module TestDb (withDb, runDb, Pool, SqlBackend) where

import Continuity.App (DB)
import Continuity.Simulation.Seed (resetDatabase)
import Control.Monad.Logger (runNoLoggingT)
import Data.ByteString.Char8 qualified as BC
import Data.Maybe (fromMaybe)
import Data.Pool (Pool)
import Database.Persist.Postgresql (createPostgresqlPool)
import Database.Persist.Sql (SqlBackend, runSqlPool)
import System.Environment (lookupEnv)
import System.IO.Unsafe (unsafePerformIO)

{-# NOINLINE sharedPool #-}
sharedPool :: Pool SqlBackend
sharedPool = unsafePerformIO $ do
  url <- fromMaybe "postgresql://continuity@localhost:54329/continuity_test" <$> lookupEnv "TEST_DATABASE_URL"
  runNoLoggingT (createPostgresqlPool (BC.pack url) 2)

-- | Fresh, seeded database for each test.
withDb :: (Pool SqlBackend -> IO a) -> IO a
withDb k = do
  runSqlPool resetDatabase sharedPool
  k sharedPool

runDb :: Pool SqlBackend -> DB a -> IO a
runDb pool act = runSqlPool act pool
