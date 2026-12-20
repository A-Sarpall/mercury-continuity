-- | Money.
--
-- All amounts inside Continuity are integer minor units (cents, USD).
-- Mercury's API sends amounts as JSON numbers in dollars
-- (@multipleOf: 0.01@). Aeson decodes JSON numbers to 'Scientific', which is
-- exact decimal, so conversion to cents happens once, at the boundary, with
-- no binary floating point anywhere.
module Continuity.Money
  ( Cents (..)
  , dollarsToCents
  , centsToScientific
  , formatUsd
  , MoneyError (..)
  ) where

import Data.Aeson (FromJSON, ToJSON)
import Data.Int (Int64)
import Data.Scientific (Scientific, floatingOrInteger, scientific)
import Data.Text (Text)
import Data.Text qualified as T
import Database.Persist.Class (PersistField)
import Database.Persist.Sql (PersistFieldSql)

newtype Cents = Cents {unCents :: Int64}
  deriving stock (Eq, Ord, Show)
  deriving newtype (Num, Enum, Real, Integral, FromJSON, ToJSON, PersistField, PersistFieldSql)

data MoneyError
  = SubCentPrecision Scientific
  | OutOfRange Scientific
  deriving stock (Eq, Show)

-- | Exact conversion of a dollar amount to cents. Rejects sub-cent precision
-- rather than rounding: a sub-cent amount from a payments API means something
-- upstream is wrong, and silently rounding money hides it.
dollarsToCents :: Scientific -> Either MoneyError Cents
dollarsToCents d
  | abs d > 1e15 = Left (OutOfRange d)
  | otherwise = case floatingOrInteger (d * 100) :: Either Double Integer of
      Right i -> Right (Cents (fromInteger i))
      Left _ -> Left (SubCentPrecision d)

centsToScientific :: Cents -> Scientific
centsToScientific (Cents c) = scientific (fromIntegral c) (-2)

-- | @formatUsd (Cents (-123456)) == "-$1,234.56"@
formatUsd :: Cents -> Text
formatUsd (Cents c) = sign <> "$" <> commas (T.pack (show whole)) <> "." <> pad2 frac
  where
    sign = if c < 0 then "-" else ""
    (whole, frac) = abs c `divMod` 100
    pad2 n = let s = T.pack (show n) in if T.length s < 2 then "0" <> s else s
    commas t =
      let chunks = reverse (T.chunksOf 3 (T.reverse t))
       in T.intercalate "," (map T.reverse chunks)
