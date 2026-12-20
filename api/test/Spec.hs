module Main (main) where

import DuplicatesSpec qualified
import EventsSpec qualified
import ImpactSpec qualified
import MercurySpec qualified
import WorldSpec qualified
import MoneySpec qualified
import RecoverySpec qualified
import ScenarioSpec qualified
import StateMachineSpec qualified
import Test.Hspec

main :: IO ()
main = hspec $ do
  describe "Money" MoneySpec.spec
  describe "StateMachine" StateMachineSpec.spec
  describe "Duplicates" DuplicatesSpec.spec
  describe "Impact" ImpactSpec.spec
  describe "Recovery" RecoverySpec.spec
  describe "Events (PostgreSQL)" EventsSpec.spec
  describe "Scenario (PostgreSQL)" ScenarioSpec.spec
  describe "Mercury sandbox adapter" MercurySpec.spec
  describe "Public-demo worlds (PostgreSQL + HTTP)" WorldSpec.spec
