-- | Deterministic payment status state machine.
--
-- States mirror Mercury's documented Transaction @status@ enum. Per Mercury's
-- Send Money guide, successful payments move @pending -> sent@; otherwise they
-- land on @cancelled@, @failed@, @reversed@ or @blocked@.
--
-- Mercury is the source of truth for a payment's status. This module does not
-- decide outcomes; it decides whether an /observed/ transition is plausible,
-- so an implausible one (e.g. @cancelled -> sent@) is quarantined for an
-- operator instead of silently rewriting history.
module Continuity.Domain.StateMachine
  ( Status (..)
  , statusText
  , parseStatus
  , canTransition
  , isTerminal
  , allStatuses
  ) where

import Data.Aeson (FromJSON (..), ToJSON (..), withText)
import Data.Text (Text)

data Status = Pending | Sent | Cancelled | Failed | Reversed | Blocked
  deriving stock (Eq, Ord, Show, Enum, Bounded)

allStatuses :: [Status]
allStatuses = [minBound .. maxBound]

statusText :: Status -> Text
statusText = \case
  Pending -> "pending"
  Sent -> "sent"
  Cancelled -> "cancelled"
  Failed -> "failed"
  Reversed -> "reversed"
  Blocked -> "blocked"

parseStatus :: Text -> Maybe Status
parseStatus t = lookup t [(statusText s, s) | s <- allStatuses]

instance ToJSON Status where toJSON = toJSON . statusText

instance FromJSON Status where
  parseJSON = withText "Status" $ \t -> maybe (fail ("unknown status " <> show t)) pure (parseStatus t)

allowed :: Status -> [Status]
allowed = \case
  Pending -> [Sent, Cancelled, Failed, Blocked]
  Sent -> [Reversed] -- e.g. an ACH return after settlement
  _ -> []

-- | Same-state is an idempotent no-op and always allowed.
canTransition :: Status -> Status -> Bool
canTransition from to = from == to || to `elem` allowed from

isTerminal :: Status -> Bool
isTerminal = null . allowed
