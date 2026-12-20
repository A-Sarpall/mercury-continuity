module Main (main) where

import Continuity.Api (Env (..), app)
import Continuity.Model (SimulationState, migrateAll)
import Continuity.Simulation.Seed (resetDatabase)
import Control.Monad (when)
import Control.Monad.Logger (runNoLoggingT)
import Data.ByteString.Char8 qualified as BC
import Data.Maybe (fromMaybe)
import Database.Persist (count)
import Database.Persist.Postgresql (createPostgresqlPool, runMigrationQuiet, runSqlPool)
import Database.Persist.Sql (Filter)
import Network.Wai.Handler.Warp (run)
import System.Environment (lookupEnv)
import System.IO (BufferMode (..), hSetBuffering, stdout)

main :: IO ()
main = do
  hSetBuffering stdout LineBuffering
  dbUrl <- fromMaybe "postgresql://continuity@localhost:54329/continuity" <$> lookupEnv "DATABASE_URL"
  port <- maybe 8000 read <$> lookupEnv "PORT"
  pool <- runNoLoggingT (createPostgresqlPool (BC.pack dbUrl) 8)
  -- Seed the synthetic world on first boot (or after a schema reset).
  seeded <- runSqlPool (runMigrationQuiet migrateAll >> count ([] :: [Filter SimulationState])) pool
  when (seeded == 0) (runSqlPool resetDatabase pool)
  putStrLn ("Continuity API (simulation mode) on http://localhost:" <> show port)
  run port (app (Env pool))
