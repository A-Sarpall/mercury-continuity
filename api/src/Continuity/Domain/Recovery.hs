-- | Recovery checklist generation.
--
-- Rules turn a customer's incident facts into a dated, owned checklist. Each
-- task has a stable @tsKey@, so regeneration is idempotent: re-running after
-- any event updates existing tasks instead of creating copies, and a
-- customer's progress is never lost.
--
-- Responsibility is explicit. Some steps belong to the customer (only they
-- can talk to their payroll provider). Some belong to Mercury (only Mercury
-- can cancel a wire still queued at a partner bank).
module Continuity.Domain.Recovery
  ( TxnView (..)
  , ObligationView (..)
  , ImpactView (..)
  , DuplicateView (..)
  , AuthorizationView (..)
  , TaskSpec (..)
  , generate
  , cancellationTarget
  , railName
  ) where

import Continuity.Money
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, addUTCTime, defaultTimeLocale, formatTime, nominalDay)

data TxnView = TxnView
  { tvId :: Text
  , tvCounterparty :: Text
  , tvAmount :: Cents -- ^ signed
  , tvRail :: Text
  , tvStatus :: Text
  , tvOutgoing :: Bool
  , tvObligationId :: Maybe Text
  , tvEta :: Maybe UTCTime
  , tvCreatedAt :: UTCTime
  }

data ObligationView = ObligationView
  { ovId :: Text
  , ovKind :: Text -- ^ bill | payroll_run | rent
  , ovDescription :: Text
  , ovReference :: Text
  , ovDueAt :: UTCTime
  , ovCounterpartyId :: Text
  , ovCounterparty :: Text
  }

data ImpactView = ImpactView {ivTxnId :: Text, ivImpact :: Text}

data DuplicateView = DuplicateView
  { dvId :: Text
  , dvStatus :: Text -- ^ open | confirmed | dismissed | resolved
  , dvTxnA :: Text
  , dvTxnB :: Text
  , dvCounterparty :: Text
  , dvExposure :: Cents
  , dvDecidedBy :: Maybe Text
  , dvConditional :: Bool -- ^ one side is dead and only matters if re-attempted
  }

data AuthorizationView = AuthorizationView
  { avId :: Text
  , avCounterpartyId :: Text
  , avCounterparty :: Text
  , avLimit :: Cents
  , avOriginalLimit :: Cents
  }

data TaskSpec = TaskSpec
  { tsKey :: Text
  , tsKind :: Text
  , tsTitle :: Text
  , tsDetail :: Text
  , tsOwner :: Text -- ^ customer | mercury
  , tsOwnerRole :: Text -- ^ admin | bookkeeper | ops
  , tsDueAt :: Maybe UTCTime
  , tsPriority :: Int -- ^ 1 = highest
  , tsTxnId :: Maybe Text
  , tsDuplicateId :: Maybe Text
  , tsObligationId :: Maybe Text
  , tsSatisfied :: Bool -- ^ the underlying condition is already met
  , tsSatisfiedBy :: Maybe Text
  }
  deriving stock (Eq, Show)

-- | Which payment of a confirmed duplicate pair may be stopped, if any.
--
-- Prefer stopping the original (earlier) payment, which is the one usually held
-- up by the incident; if it already went out, stop the still-pending replacement.
-- A conditional pair (one side already dead) has no target: its live side is the
-- customer's legitimate replacement and must not be cancelled.
cancellationTarget :: Bool -> TxnView -> TxnView -> Maybe TxnView
cancellationTarget conditional a b
  | conditional = Nothing
  | tvStatus original == "pending" && live other = Just original
  | tvStatus original == "sent" && tvStatus other == "pending" = Just other
  | otherwise = Nothing
  where
    (original, other) = if (tvCreatedAt a, tvId a) <= (tvCreatedAt b, tvId b) then (a, b) else (b, a)
    live t = tvStatus t `elem` ["pending", "sent"]

-- | "Kestrel invoice INV-2231", without repeating a reference already in the description.
describe :: ObligationView -> Text
describe ob
  | T.null (ovReference ob) || ovReference ob `T.isInfixOf` ovDescription ob = ovDescription ob
  | otherwise = ovDescription ob <> " (" <> ovReference ob <> ")"

railName :: Text -> Text
railName r = fromMaybe r (lookup r names)
  where
    names =
      [ ("ach", "ACH transfer")
      , ("domestic_wire", "domestic wire")
      , ("international_wire", "international wire")
      , ("wire_drawdown", "wire drawdown")
      , ("check", "check")
      , ("internal", "internal transfer")
      , ("card", "card payment")
      ]

dayLabel :: UTCTime -> Text
dayLabel = T.pack . formatTime defaultTimeLocale "%b %-d"

days :: Double -> UTCTime -> UTCTime
days n = addUTCTime (realToFrac n * nominalDay)

task :: Text -> Text -> Text -> Text -> TaskSpec
task key kind title detail =
  TaskSpec
    { tsKey = key
    , tsKind = kind
    , tsTitle = title
    , tsDetail = detail
    , tsOwner = "customer"
    , tsOwnerRole = "admin"
    , tsDueAt = Nothing
    , tsPriority = 2
    , tsTxnId = Nothing
    , tsDuplicateId = Nothing
    , tsObligationId = Nothing
    , tsSatisfied = False
    , tsSatisfiedBy = Nothing
    }

isLive :: TxnView -> Bool
isLive t = tvStatus t `elem` ["pending", "sent"]

generate ::
  UTCTime ->
  Map Text TxnView ->
  Map Text ObligationView ->
  [ImpactView] ->
  [DuplicateView] ->
  [AuthorizationView] ->
  [TaskSpec]
generate now txns obligations impacts duplicates auths =
  sortOn order (concatMap fromImpact impacts ++ concatMap fromDuplicate duplicates ++ mapMaybe fromAuth auths)
  where
    order t = (tsSatisfied t, tsPriority t, isNothing (tsDueAt t), tsDueAt t, tsKey t)

    liveFor obId exclude =
      [ t | t <- Map.elems txns, tvOutgoing t, isLive t, tvObligationId t == Just obId, tvId t /= exclude
      ]

    -- R1 / R4: cancelled and delayed outgoing payments
    fromImpact iv = case Map.lookup (ivTxnId iv) txns of
      Just t | tvOutgoing t -> impactTasks t (ivImpact iv) (tvObligationId t >>= (`Map.lookup` obligations))
      _ -> []

    impactTasks t "cancelled" mob =
      let replacement = mob >>= \ob -> listToMaybe (liveFor (ovId ob) (tvId t))
          isDrawdown = tvRail t == "wire_drawdown"
          who = maybe (tvCounterparty t) ovCounterparty mob
          amt = formatUsd (abs (tvAmount t))
          what = maybe (amt <> " to " <> who) ovDescription mob
          detail
            | isDrawdown =
                "Mercury cancelled " <> who <> "'s " <> amt <> " drawdown, and " <> who
                  <> " may not have received a rejection notice. Pay them directly (ACH is not affected) and ask them not to re-request this drawdown, or you could pay twice."
            | otherwise =
                "The " <> railName (tvRail t) <> " was cancelled and will not complete, so " <> what
                  <> " is still unpaid. Send a new payment, or confirm with the recipient that it is no longer due."
          -- Stays in the list once a replacement exists, marked done: the customer did pay another way.
          payAnotherWay =
            (task ("review_cancelled:" <> tvId t) "review_cancelled"
              ("Pay " <> who <> " another way: the original " <> railName (tvRail t) <> " was cancelled")
              detail)
              { tsDueAt = Just (maybe (days 1 now) ovDueAt mob)
              , tsPriority = if isDrawdown || fmap ovKind mob == Just "payroll_run" then 1 else 2
              , tsTxnId = Just (tvId t)
              , tsObligationId = ovId <$> mob
              , tsSatisfied = isJust replacement
              }
          confirm = case (mob, replacement) of
            (Just ob, Just r) ->
              [ (task ("confirm_replacement:" <> tvId t) "confirm_replacement"
                  ("Confirm " <> ovCounterparty ob <> " received your replacement payment")
                  ( "The original " <> railName (tvRail t) <> " for " <> ovDescription ob <> " was cancelled. You sent a "
                      <> formatUsd (abs (tvAmount r)) <> " " <> railName (tvRail r) <> " instead (status: " <> tvStatus r
                      <> "). Confirm with " <> ovCounterparty ob <> " that it arrived and that they won't also collect the original."
                  ))
                  { tsDueAt = Just (ovDueAt ob)
                  , tsPriority = if ovKind ob == "payroll_run" then 1 else 2
                  , tsTxnId = Just (tvId r)
                  , tsObligationId = Just (ovId ob)
                  }
              ]
            _ -> []
       in payAnotherWay : confirm
    impactTasks t "delayed" (Just ob)
      | ovDueAt ob <= days 2 now =
          [ (task ("expedite:" <> tvId t) "expedite"
              ("Expedite delayed " <> railName (tvRail t) <> " to " <> ovCounterparty ob)
              ( formatUsd (abs (tvAmount t)) <> " for " <> describe ob
                  <> " is still queued and is due " <> dayLabel (ovDueAt ob) <> ". Candidate for manual processing."
              ))
              { tsOwner = "mercury"
              , tsOwnerRole = "ops"
              , tsDueAt = Just (ovDueAt ob)
              , tsPriority = 1
              , tsTxnId = Just (tvId t)
              , tsObligationId = Just (ovId ob)
              }
          ]
    impactTasks _ _ _ = []

    -- R2: possible duplicate payments
    fromDuplicate d = case (Map.lookup (dvTxnA d) txns, Map.lookup (dvTxnB d) txns) of
      (Just a, Just b) ->
        let pending = filter ((== "pending") . tvStatus) [a, b]
            -- Due before the queued payment can process; never in the past.
            due = case mapMaybe tvEta pending of
              [] -> Nothing
              xs -> Just (max now (minimum xs))
            bothSettled = tvStatus a == "sent" && tvStatus b == "sent"
            review =
              (task ("review_duplicate:" <> dvId d) "review_duplicate"
                ("Review possible double payment to " <> dvCounterparty d)
                ( if dvConditional d
                  then
                    "A canceled payment to " <> dvCounterparty d <> " and its replacement cover the same obligation. If the original is re-attempted, "
                      <> formatUsd (dvExposure d) <> " would be paid twice. Confirm the risk, or dismiss it if the recipient has confirmed it won't re-attempt."
                  else
                    "Two live payments to " <> dvCounterparty d <> " look like the same obligation ("
                      <> formatUsd (dvExposure d) <> " at risk). Confirm it's a duplicate, or dismiss it if both are intended."
                ))
                { tsDueAt = due
                , tsPriority = 1
                , tsDuplicateId = Just (dvId d)
                , tsSatisfied = dvStatus d /= "open"
                , tsSatisfiedBy = dvDecidedBy d
                }
            remedy
              | dvStatus d == "confirmed" && dvConditional d =
                  -- The live payment is the customer's legitimate replacement. Never cancel it;
                  -- the risk is the dead original being re-attempted.
                  let dead = filter ((`notElem` ["pending", "sent"]) . tvStatus) [a, b]
                      what = maybe "original payment" (railName . tvRail) (listToMaybe dead)
                   in [ (task ("prevent_reattempt:" <> dvId d) "prevent_reattempt"
                          ("Make sure the canceled " <> what <> " to " <> dvCounterparty d <> " is not re-attempted")
                          ( "Your replacement payment stands. If the canceled " <> what <> " is re-requested, "
                              <> dvCounterparty d <> " would be paid " <> formatUsd (dvExposure d)
                              <> " twice. Lower the authorization limit or get written confirmation that it won't be re-requested, then mark this done."
                          ))
                          { tsOwnerRole = "admin"
                          , tsPriority = 1
                          , tsDuplicateId = Just (dvId d)
                          }
                      ]
              | dvStatus d == "confirmed"
              , Just target <- cancellationTarget False a b =
                  [ (task ("cancel_duplicate:" <> dvId d) "cancel_duplicate"
                      ("Cancel queued " <> railName (tvRail target) <> " to " <> dvCounterparty d <> " before it is processed")
                      ( "The customer confirmed a duplicate. The original " <> formatUsd (abs (tvAmount target)) <> " "
                          <> railName (tvRail target)
                          <> " is still queued at the partner bank. Cancel it before processing resumes so the recipient is paid once."
                      ))
                      { tsOwner = "mercury"
                      , tsOwnerRole = "ops"
                      , tsDueAt = max now <$> tvEta target -- as soon as possible; never already overdue
                      , tsPriority = 1
                      , tsTxnId = Just (tvId target)
                      , tsDuplicateId = Just (dvId d)
                      }
                  ]
              | bothSettled && dvStatus d `elem` ["confirmed", "resolved"] =
                  [ (task ("request_refund:" <> dvId d) "request_refund"
                      ("Ask " <> dvCounterparty d <> " to refund the duplicate payment")
                      ( "Both payments to " <> dvCounterparty d <> " completed, so " <> formatUsd (dvExposure d)
                          <> " was paid twice. Request a refund, or a credit against the next invoice."
                      ))
                      { tsOwnerRole = "bookkeeper"
                      , tsDueAt = Just (days 7 now)
                      , tsDuplicateId = Just (dvId d)
                      , tsSatisfied = dvStatus d == "resolved"
                      , tsSatisfiedBy = dvDecidedBy d
                      }
                  ]
              | otherwise = []
         in review : remedy
      _ -> []

    -- R3: lowered drawdown limits must be restored before the next payroll
    fromAuth a
      | avLimit a >= avOriginalLimit a = Nothing
      | otherwise =
          let nextPayroll = case [ ovDueAt o | o <- Map.elems obligations, ovCounterpartyId o == avCounterpartyId a, ovKind o == "payroll_run", ovDueAt o > now
                                 ] of
                [] -> Nothing
                xs -> Just (minimum xs)
              due = days (-2) <$> nextPayroll
           in Just
                (task ("restore_authorization:" <> avId a) "restore_authorization"
                  ("Restore " <> avCounterparty a <> "'s wire drawdown limit before your next payroll")
                  ( "The limit was lowered to " <> formatUsd (avLimit a) <> " during the incident, as Mercury advised. Restore it to "
                      <> formatUsd (avOriginalLimit a)
                      <> maybe "" (\p -> " before payroll on " <> dayLabel p) nextPayroll
                      <> ", or the next drawdown will be rejected."
                  ))
                  { tsDueAt = due
                  , tsPriority = case due of
                      Just x | x <= days 7 now -> 1
                      _ -> 2
                  }
