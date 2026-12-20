-- | Deterministic duplicate /financial payment/ detection.
--
-- Answers "could this business pay the same obligation twice?". This is a
-- different concern from webhook de-duplication ("have we already processed
-- this event?", see "Continuity.Events"), and the two never share code.
--
-- Principles:
--
-- * Pure: no database, no clock, no randomness. Same inputs, same matches,
--   same scores, same explanations.
-- * Hard gates before scoring: a pair is considered only if money could still
--   move twice, the recipient matches, the amount matches, and the payments
--   are close in time. Points never rescue a pair that fails a gate.
-- * Every point maps to a sentence a customer can read. Counter-evidence
--   (a recurring series, different invoice numbers) is shown, not hidden.
-- * Detection only. Nothing here initiates, cancels or modifies a payment.
module Continuity.Domain.Duplicates
  ( Rail (..)
  , railText
  , parseRail
  , railLabel
  , PaymentFacts (..)
  , Reason (..)
  , Match (..)
  , Config (..)
  , defaultConfig
  , evaluatePair
  , findDuplicates
  , normalizeName
  , referenceTokens
  , recurringCadence
  , isDeadStatus
  ) where

import Continuity.Money
import Data.Aeson (FromJSON, ToJSON)
import Data.Char (isAlphaNum, isDigit, isUpper, toUpper)
import Data.List (sortOn, tails)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Ord (Down (..))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, diffUTCTime)
import GHC.Generics (Generic)
import Text.Printf (printf)

data Rail = Ach | DomesticWire | InternationalWire | WireDrawdown | Check | Card | Internal
  deriving stock (Eq, Ord, Show, Enum, Bounded)

railText :: Rail -> Text
railText = \case
  Ach -> "ach"
  DomesticWire -> "domestic_wire"
  InternationalWire -> "international_wire"
  WireDrawdown -> "wire_drawdown"
  Check -> "check"
  Card -> "card"
  Internal -> "internal"

parseRail :: Text -> Maybe Rail
parseRail t = lookup t [(railText r, r) | r <- [minBound .. maxBound]]

railLabel :: Rail -> Text
railLabel = \case
  Ach -> "ACH transfer"
  DomesticWire -> "domestic wire"
  InternationalWire -> "international wire"
  WireDrawdown -> "wire drawdown"
  Check -> "check"
  Card -> "card payment"
  Internal -> "internal transfer"

-- | "an ACH transfer", "a domestic wire".
withArticle :: Text -> Text
withArticle w = (if T.take 1 (T.toLower w) `elem` ["a", "e", "i", "o", "u"] then "an " else "a ") <> w

-- | Statuses after which a payment cannot move money by itself.
isDeadStatus :: Text -> Bool
isDeadStatus s = s `elem` ["cancelled", "failed", "reversed", "blocked"]

-- | Rails where the /originator/ (not the customer) can re-initiate a cancelled pull.
retryableByOriginator :: Rail -> Bool
retryableByOriginator = (== WireDrawdown)

data PaymentFacts = PaymentFacts
  { pfId :: Text
  , pfAmount :: Cents -- ^ positive magnitude of the outgoing payment
  , pfCounterpartyId :: Maybe Text
  , pfCounterpartyName :: Text
  , pfDestination :: Maybe Text -- ^ fingerprint of routing + account number
  , pfRail :: Rail
  , pfStatus :: Text
  , pfCreatedAt :: UTCTime
  , pfReference :: Text
  , pfObligationId :: Maybe Text
  , pfIncidentAffected :: Bool
  }
  deriving stock (Eq, Show)

data Reason = Reason {signal :: Text, detail :: Text, points :: Int}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

data Match = Match
  { pairKey :: Text -- ^ order-independent identity, for idempotent upserts
  , paymentIds :: (Text, Text)
  , score :: Int
  , confidence :: Text -- ^ "high" | "medium"
  , reasons :: [Reason]
  , counterEvidence :: [Reason]
  , riskSummary :: Text
  , conditional :: Bool -- ^ only a risk if an originator re-initiates a cancelled pull
  }
  deriving stock (Eq, Show)

data Config = Config
  { flagThreshold :: Int
  , highThreshold :: Int
  , nearAmountBps :: Integer -- ^ basis points of tolerance for "nearly equal"
  , nearAmountMax :: Cents -- ^ absolute cap on that tolerance (wire fees)
  , windowDays :: Double
  }

defaultConfig :: Config
defaultConfig =
  Config {flagThreshold = 55, highThreshold = 75, nearAmountBps = 50, nearAmountMax = Cents 5000, windowDays = 21}

-- Normalization ------------------------------------------------------------

-- | "Kestrel Machining Co." == "kestrel machining" == "KESTREL MACHINING, INC"
normalizeName :: Text -> Text
normalizeName =
  T.unwords . filter (`notElem` suffixes) . T.words . T.map clean . T.replace "&" " and " . T.toLower
  where
    clean c = if isAlphaNum c then c else ' '
    suffixes = ["inc", "incorporated", "llc", "l", "c", "ltd", "limited", "co", "corp", "corporation", "company", "plc", "gmbh", "pbc"]

-- | Invoice / PO / payroll-run identifiers, normalized so that
-- @INV-2231@, @inv-2231@ and @INV2231@ compare equal. A token is a run of
-- letters/digits/dashes that starts with a letter and contains at least two
-- digits, or a bare number of 5+ digits (so years like "2026" don't count).
referenceTokens :: Text -> Set Text
referenceTokens = Set.fromList . go . T.words . T.map sep
  where
    sep c = if isAlphaNum c || c == '-' || c == '_' then c else ' '
    go = concatMap token
    token w =
      let compact = T.toUpper (T.filter (\c -> c /= '-' && c /= '_') w)
          digits = T.length (T.filter isDigit compact)
          hasLetterPrefix = case T.uncons compact of
            Just (c, _) -> isUpper (toUpper c) && not (isDigit c)
            Nothing -> False
       in [ compact
          | not (T.null compact)
          , (hasLetterPrefix && digits >= 2 && T.any isDigit compact) || (digits >= 5 && digits == T.length compact)
          ]

-- Helpers -------------------------------------------------------------------

daysBetween :: UTCTime -> UTCTime -> Double
daysBetween a b = abs (realToFrac (diffUTCTime a b)) / 86400

data AmountRelation = Exact | Near Cents

amountRelation :: Config -> Cents -> Cents -> Maybe AmountRelation
amountRelation cfg a b
  | a == b = Just Exact
  | diff <= tolerance = Just (Near diff)
  | otherwise = Nothing
  where
    diff = abs (a - b)
    tolerance = min (nearAmountMax cfg) (Cents (fromInteger (toInteger (unCents (max a b)) * nearAmountBps cfg `div` 10000)))

recipientReason :: PaymentFacts -> PaymentFacts -> Maybe Reason
recipientReason p q
  | isJust (pfCounterpartyId p) && pfCounterpartyId p == pfCounterpartyId q =
      Just (Reason "recipient" ("Both payments go to the same saved recipient (" <> pfCounterpartyName p <> ").") 35)
  | isJust (pfDestination p) && pfDestination p == pfDestination q =
      Just (Reason "recipient" "Both payments go to the same destination bank account under different recipient records." 35)
  | not (T.null np) && np == normalizeName (pfCounterpartyName q) =
      Just
        ( Reason
            "recipient"
            ("Recipient names match after normalization (\x201C" <> pfCounterpartyName p <> "\x201D / \x201C" <> pfCounterpartyName q <> "\x201D).")
            20
        )
  | otherwise = Nothing
  where
    np = normalizeName (pfCounterpartyName p)

canStillMove :: PaymentFacts -> Bool
canStillMove p = not (isDeadStatus (pfStatus p)) || retryableByOriginator (pfRail p)

-- | Median gap in days if the payments form a regular series: at least three
-- payments, every gap within 20% of the median, median of at least 6 days.
recurringCadence :: [UTCTime] -> Maybe Double
recurringCadence times
  | length sorted < 3 = Nothing
  | med < 6 = Nothing
  | all (\g -> abs (g - med) <= 0.2 * med) gaps = Just med
  | otherwise = Nothing
  where
    sorted = Set.toAscList (Set.fromList times)
    gaps = zipWith daysBetween (drop 1 sorted) sorted
    med = median gaps
    median xs =
      let s = sortOn id xs
          n = length s
       in if even n then (s !! (n `div` 2 - 1) + s !! (n `div` 2)) / 2 else s !! (n `div` 2)

fmt1 :: Double -> Text
fmt1 = T.pack . printf "%.1f"

fmt0 :: Double -> Text
fmt0 = T.pack . printf "%.0f"

-- Scoring -------------------------------------------------------------------

-- | Score one pair (order-independent). 'Nothing' when any gate fails or the
-- score is below the flag threshold. @history@ holds the recipient's settled
-- payments of a similar amount, used only to recognize a recurring series.
evaluatePair :: Config -> [PaymentFacts] -> PaymentFacts -> PaymentFacts -> Maybe Match
evaluatePair cfg history p q = do
  -- Gate 1: two distinct payments, both able to move money
  if pfId p == pfId q || not (canStillMove p && canStillMove q) then Nothing else Just ()
  -- Gate 2: same recipient
  recipient <- recipientReason p q
  -- Gate 3: same or nearly same amount
  amountRel <- amountRelation cfg (pfAmount p) (pfAmount q)
  -- Gate 4: close in time
  let gap = daysBetween (pfCreatedAt p) (pfCreatedAt q)
  if gap > windowDays cfg then Nothing else Just ()

  let amountReason = case amountRel of
        Exact -> Reason "amount" ("Identical amount: " <> formatUsd (pfAmount p) <> ".") 30
        Near d ->
          Reason
            "amount"
            ( "Amounts differ by only " <> formatUsd d <> " (" <> formatUsd (pfAmount p) <> " vs "
                <> formatUsd (pfAmount q) <> "), consistent with a wire fee."
            )
            15
      obligationReason =
        [ Reason "obligation" "Both payments are linked to the same bill or payroll run." 30
        | isJust (pfObligationId p) && pfObligationId p == pfObligationId q
        ]
      pRefs = referenceTokens (pfReference p)
      qRefs = referenceTokens (pfReference q)
      shared = Set.intersection pRefs qRefs
      refReason =
        [ Reason "reference" ("Both references cite " <> T.intercalate ", " (Set.toAscList shared) <> ".") 20
        | not (Set.null shared)
        ]
      refCounter =
        [ Reason
            "reference"
            ( "References cite different identifiers (" <> T.intercalate ", " (Set.toAscList pRefs) <> " vs "
                <> T.intercalate ", " (Set.toAscList qRefs) <> "), suggesting separate invoices."
            )
            (-30)
        | Set.null shared && not (Set.null pRefs) && not (Set.null qRefs)
        ]
      timingReason
        | gap <= 3 = Reason "timing" ("Created " <> fmt1 gap <> " days apart.") 10
        | otherwise = Reason "timing" ("Created " <> fmt0 gap <> " days apart.") 5
      replacement =
        [ Reason
            "replacement_pattern"
            ( "The " <> railLabel (pfRail a) <> " was affected by an incident and " <> withArticle (railLabel (pfRail b))
                <> " to the same recipient followed: a typical manual replacement."
                <> (if isDeadStatus (pfStatus a) then "" else " If the original still completes, the recipient is paid twice.")
            )
            15
        | pfRail p /= pfRail q
        , pfIncidentAffected p || pfIncidentAffected q
        , let (a, b) = if pfIncidentAffected p then (p, q) else (q, p)
        ]
      retry =
        [ Reason
            "originator_retry"
            ("The " <> railLabel (pfRail x) <> " was " <> pfStatus x <> ", but the originator can re-initiate it.")
            10
        | x <- [p, q]
        , isDeadStatus (pfStatus x)
        , retryableByOriginator (pfRail x)
        ]
      recurring =
        [ Reason
            "recurring"
            ( "This recipient is paid this amount on a regular ~" <> fmt0 c
                <> "-day cycle, and these payments fall on consecutive cycles."
            )
            (-50)
        | Just c <- [recurringCadence (map pfCreatedAt (history ++ [p, q]))]
        , abs (gap - c) <= 0.25 * c
        ]
      positives = [recipient, amountReason] ++ obligationReason ++ refReason ++ [timingReason] ++ replacement ++ retry
      negatives = refCounter ++ recurring
      raw = max 0 (min 100 (sum (map points positives) + sum (map points negatives)))
      isConditional = any (isDeadStatus . pfStatus) [p, q]
      -- A cancelled pull only moves money if the originator re-requests it:
      -- real but conditional risk, never reported as high confidence.
      finalScore = if isConditional then min raw (highThreshold cfg - 1) else raw
      exposure = max (pfAmount p) (pfAmount q)
      (k1, k2) = if pfId p <= pfId q then (pfId p, pfId q) else (pfId q, pfId p)
      summary
        | isConditional =
            let dead = if isDeadStatus (pfStatus p) then p else q
             in formatUsd exposure <> " could be paid twice to " <> pfCounterpartyName p <> " if the "
                  <> railLabel (pfRail dead) <> " is re-requested."
        | otherwise = "Up to " <> formatUsd exposure <> " could be paid twice to " <> sentenceEnd (pfCounterpartyName p)
      sentenceEnd n = if "." `T.isSuffixOf` n then n else n <> "."
  if finalScore < flagThreshold cfg
    then Nothing
    else
      Just
        Match
          { pairKey = k1 <> ":" <> k2
          , paymentIds = (k1, k2)
          , score = finalScore
          , confidence = if finalScore >= highThreshold cfg then "high" else "medium"
          , reasons = positives
          , counterEvidence = negatives
          , riskSummary = summary
          , conditional = isConditional
          }

-- | All flagged pairs among recent outgoing payments, highest score first.
-- @settled@ are older or settled payments used only to recognize recurring
-- series; pairs are drawn from @candidates@ only.
findDuplicates :: Config -> [PaymentFacts] -> [PaymentFacts] -> [Match]
findDuplicates cfg settled candidates =
  sortOn (\m -> (Down (score m), pairKey m)) $
    [ m
    | (p : rest) <- tails (sortOn (\x -> (pfCreatedAt x, pfId x)) candidates)
    , q <- rest
    , let hist =
            [ h
            | h <- Map.findWithDefault [] (seriesKey p) bySeries
            , pfId h /= pfId p
            , pfId h /= pfId q
            , isJust (amountRelation cfg (pfAmount h) (pfAmount p))
            ]
    , Just m <- [evaluatePair cfg hist p q]
    ]
  where
    seriesKey x = maybe (normalizeName (pfCounterpartyName x)) id (pfCounterpartyId x)
    bySeries = Map.fromListWith (++) [(seriesKey h, [h]) | h <- settled]
