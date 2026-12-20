module MoneySpec (spec) where

import Continuity.Money
import Test.Hspec

spec :: Spec
spec = do
  it "converts exact decimal dollars to cents" $ do
    dollarsToCents 212480.17 `shouldBe` Right (Cents 21248017)
    dollarsToCents (-0.01) `shouldBe` Right (Cents (-1))
    dollarsToCents 0.1 `shouldBe` Right (Cents 10)
  it "handles values that are inexact in binary floating point" $
    -- 0.1 + 0.2 /= 0.3 in IEEE 754; Scientific is exact.
    dollarsToCents (0.1 + 0.2) `shouldBe` Right (Cents 30)
  it "rejects sub-cent precision instead of rounding" $
    dollarsToCents 10.005 `shouldBe` Left (SubCentPrecision 10.005)
  it "formats USD with grouping and sign" $ do
    formatUsd (Cents 21248017) `shouldBe` "$212,480.17"
    formatUsd (Cents (-123456)) `shouldBe` "-$1,234.56"
    formatUsd (Cents 5) `shouldBe` "$0.05"
    formatUsd (Cents 100000000) `shouldBe` "$1,000,000.00"
