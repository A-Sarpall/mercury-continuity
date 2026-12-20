module StateMachineSpec (spec) where

import Continuity.Domain.StateMachine
import Test.Hspec

spec :: Spec
spec = do
  it "allows Mercury's documented paths" $ do
    canTransition Pending Sent `shouldBe` True
    canTransition Pending Cancelled `shouldBe` True
    canTransition Pending Failed `shouldBe` True
    canTransition Pending Blocked `shouldBe` True
    canTransition Sent Reversed `shouldBe` True
  it "treats a repeated status as an idempotent no-op" $
    all (\s -> canTransition s s) allStatuses `shouldBe` True
  it "never resurrects a terminal payment" $
    [(a, b) | a <- allStatuses, isTerminal a, b <- allStatuses, a /= b, canTransition a b] `shouldBe` []
  it "never moves back to pending" $
    [a | a <- allStatuses, a /= Pending, canTransition a Pending] `shouldBe` []
  it "round-trips status text" $
    map (parseStatus . statusText) allStatuses `shouldBe` map Just allStatuses
