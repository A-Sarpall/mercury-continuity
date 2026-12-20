-- | Incident impact classification.
--
-- Given an incident's scope and one transaction's facts, decide whether and
-- how the incident affected it, and whether that is /confirmed/ (derived from
-- an observed status or timestamp) or /estimated/ (inferred from scope alone).
module Continuity.Domain.Impact
  ( Impact (..)
  , impactText
  , Certainty (..)
  , certaintyText
  , Scope (..)
  , TxnFacts (..)
  , ImpactResult (..)
  , classify
  ) where

import Continuity.Money
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, diffUTCTime)
import Text.Printf (printf)

data Impact
  = ImpactCancelled -- ^ will not complete; something must replace it
  | ImpactDelayed -- ^ still pending, past its expected delivery
  | ImpactAtRisk -- ^ pending on a disrupted rail, not yet late
  | ImpactCompletedLate -- ^ completed after its expected delivery
  deriving stock (Eq, Show, Enum, Bounded)

impactText :: Impact -> Text
impactText = \case
  ImpactCancelled -> "cancelled"
  ImpactDelayed -> "delayed"
  ImpactAtRisk -> "at_risk"
  ImpactCompletedLate -> "completed_late"

data Certainty = Confirmed | Estimated
  deriving stock (Eq, Show)

certaintyText :: Certainty -> Text
certaintyText = \case
  Confirmed -> "confirmed"
  Estimated -> "estimated"

data Scope = Scope
  { scopeBanks :: [Text]
  , scopeRails :: [Text]
  , scopeRestored :: [Text]
  , scopeDirections :: [Text] -- ^ "outgoing" | "incoming"
  , scopeStart :: UTCTime
  , scopeEnd :: Maybe UTCTime -- ^ Nothing = ongoing
  }

data TxnFacts = TxnFacts
  { tfBank :: Text
  , tfRail :: Text
  , tfDirection :: Text
  , tfStatus :: Text
  , tfAmount :: Cents -- ^ signed
  , tfCreatedAt :: UTCTime
  , tfEta :: Maybe UTCTime
  , tfPostedAt :: Maybe UTCTime
  , tfFailedAt :: Maybe UTCTime
  }

data ImpactResult = ImpactResult
  { irImpact :: Impact
  , irCertainty :: Certainty
  , irExplanation :: Text
  }
  deriving stock (Eq, Show)

-- | Was the payment in flight at some point during the incident window?
overlapsWindow :: Scope -> UTCTime -> TxnFacts -> Bool
overlapsWindow s now t =
  tfCreatedAt t <= maybe now id (scopeEnd s) && case settledAt of
    Just at -> at >= scopeStart s
    Nothing -> True
  where
    settledAt = case tfPostedAt t of
      Just p -> Just p
      Nothing -> tfFailedAt t

classify :: Scope -> UTCTime -> TxnFacts -> Maybe ImpactResult
classify s now t
  | tfBank t `notElem` scopeBanks s = Nothing
  | tfRail t `notElem` scopeRails s = Nothing
  | tfDirection t `notElem` scopeDirections s = Nothing
  | not (overlapsWindow s now t) = Nothing
  | tfStatus t `elem` ["cancelled", "failed"] =
      Just $
        ImpactResult
          ImpactCancelled
          Confirmed
          ( "This " <> amount <> " payment was " <> tfStatus t
              <> " during the incident and will not complete. Anything it was meant to pay is still outstanding unless paid another way."
          )
  | tfStatus t == "pending" =
      let late = maybe False (< now) (tfEta t)
          restored = tfRail t `elem` scopeRestored s
       in Just $
            if late
              then
                ImpactResult
                  ImpactDelayed
                  Confirmed
                  ( "Still pending past its expected delivery date. "
                      <> if restored
                        then "Processing has resumed on this payment method; it is expected to complete without action."
                        else "It is queued and will be processed once service is restored."
                  )
              else
                ImpactResult
                  ImpactAtRisk
                  Estimated
                  "Pending on an affected payment method at an affected partner bank. It is not late yet, but may be delayed."
  | tfStatus t == "sent"
  , Just eta <- tfEta t
  , Just posted <- tfPostedAt t
  , posted > eta =
      let hours = realToFrac (diffUTCTime posted eta) / 3600 :: Double
          lag = if hours >= 24 then T.pack (printf "%.1f days" (hours / 24)) else T.pack (printf "%.0f hours" hours)
       in Just (ImpactResult ImpactCompletedLate Confirmed ("Completed " <> lag <> " after its expected delivery date. No action needed."))
  | otherwise = Nothing
  where
    amount = formatUsd (abs (tfAmount t))
