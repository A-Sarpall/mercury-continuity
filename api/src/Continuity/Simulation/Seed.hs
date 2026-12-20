-- | Deterministic synthetic world.
--
-- Every company, person, account and payment here is fictional. Names were
-- chosen to be generic; any resemblance to a real business is unintended.
-- Partner banks are the two banks Mercury names publicly, because the
-- replayed incident is modelled on a real, publicly documented disruption at
-- one of them (docs/RESEARCH.md §2). Only the bank names are real.
--
-- The demo clock starts Tuesday 2026-12-08 11:00 ET, shortly before the first
-- public status update about the December 2026 disruption.
module Continuity.Simulation.Seed
  ( resetDatabase
  , isWorldName
  , seedVersion
  , startTime
  , utc
  , uid
  , choice
  , column
  ) where

import Continuity.App
import Continuity.Json
import Continuity.Model
import Continuity.Money
import Control.Monad (forM_, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Bits (shiftL, shiftR, xor, (.&.))
import Data.ByteString qualified as BS
import Data.IORef
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time hiding (utc)
import Data.UUID qualified as UUID
import Data.UUID.V5 qualified as V5
import Data.Word (Word64)
import Database.Persist
import Database.Persist.Sql (Single (..), rawExecute, rawSql, runMigrationQuiet)
import Control.Monad.IO.Class (liftIO)

seedVersion :: Text
seedVersion = "2026-12-19.1"

choice, column :: Text
choice = "choice"
column = "column"

utc :: Integer -> Int -> Int -> Int -> Int -> UTCTime
utc y m d h mi = UTCTime (fromGregorian y m d) (secondsToDiffTime (fromIntegral (h * 3600 + mi * 60)))

-- | 2026-12-08 16:00Z = 11:00 ET
startTime :: UTCTime
startTime = utc 2026 12 8 16 0

d26 :: Int -> Int -> Int -> Int -> UTCTime
d26 = utc 2026

ns :: UUID.UUID
ns = fromMaybe UUID.nil (UUID.fromText "6f1c7a52-2b5e-4c0e-9a51-3c8f0d2e9b11")

-- | Stable, Mercury-style UUID for a synthetic entity.
uid :: [Text] -> Text
uid parts = UUID.toText (V5.generateNamed ns (BS.unpack (encodeUtf8 (T.intercalate "/" parts))))

-- | "w_" followed by 32 lowercase hex characters (see "Continuity.World").
isWorldName :: Text -> Bool
isWorldName s = case T.stripPrefix "w_" s of
  Just rest -> T.length rest == 32 && T.all (`elem` ("0123456789abcdef" :: String)) rest
  Nothing -> False

fingerprint :: [Text] -> Text
fingerprint parts = T.take 24 (T.pack (show (hash (encodeUtf8 (T.intercalate "|" parts)) :: Digest SHA256)))

-- | Drop everything and rebuild the synthetic world in the current schema:
-- @public@ locally, or the visitor's own schema in the public demo
-- ("Continuity.World").
resetDatabase :: DB ()
resetDatabase = do
  current <- rawSql "SELECT coalesce(current_schema(), 'public')::text" []
  s <- case current of
    [Single s] | s == "public" || isWorldName s -> pure s
    _ -> throwApp 500 "Refusing to reset an unexpected schema."
  rawExecute ("DROP SCHEMA IF EXISTS " <> s <> " CASCADE") []
  rawExecute ("CREATE SCHEMA " <> s) []
  _ <- runMigrationQuiet migrateAll
  insertKey (PartnerBankKey choice) (PartnerBank "Choice Financial Group")
  insertKey (PartnerBankKey column) (PartnerBank "Column N.A.")
  user "ops-jordan" Nothing "Jordan Ellis" "ops_lead" "Incident Commander, Banking Ops"
  user "ops-sam" Nothing "Sam Whitaker" "ops_agent" "Payments Operations Specialist"
  halcyon
  fernway
  tallgrass
  orbital
  marrow
  generated
  insertKey (SimulationStateKey 1) (SimulationState startTime (JSONB []) seedVersion)

-- Builders ------------------------------------------------------------------------

org :: Text -> Text -> Text -> Text -> DB OrganizationId
org key name industry description = do
  let k = OrganizationKey key
  insertKey k (Organization name industry description)
  pure k

user :: Text -> Maybe OrganizationId -> Text -> Text -> Text -> DB ()
user key o name r title =
  insertKey (AppUserKey key) (AppUser o name email r title)
  where
    email = T.toLower (T.takeWhile (/= ' ') name) <> "@" <> maybe "continuity-ops" unOrganizationKey o <> ".example"

account :: OrganizationId -> Text -> Text -> Text -> Text -> Text -> Cents -> DB Text
account o key name kind last4 bank opening = do
  let aid = uid [unOrganizationKey o, "account", key]
  insertKey (AccountKey aid) (Account o name kind last4 (PartnerBankKey bank) opening)
  pure aid

cp :: OrganizationId -> Text -> Text -> Text -> Maybe Text -> DB Text
cp o key name category last4 = do
  let cid = uid [unOrganizationKey o, "cp", key]
  insertKey
    (CounterpartyKey cid)
    (Counterparty o name category (fingerprint [unOrganizationKey o, key] <$ last4) last4)
  pure cid

obligation :: OrganizationId -> Text -> Text -> Text -> Text -> Text -> Cents -> UTCTime -> Maybe Int -> DB ()
obligation o key cpId kind ref description amount due employees =
  insertKey (ObligationKey (uid [unOrganizationKey o, "obl", key])) (Obligation o (CounterpartyKey cpId) kind ref description amount due employees)

data T = T
  { tKey :: Text
  , tAccount :: Text
  , tCp :: Maybe Text
  , tName :: Text
  , tAmount :: Cents
  , tKind :: Text
  , tRail :: Text
  , tStatus :: Text
  , tCreated :: UTCTime
  , tPosted :: Maybe UTCTime
  , tEta :: Maybe UTCTime
  , tMemo :: Text
  }

txn :: OrganizationId -> T -> DB Text
txn o T {..} = do
  let tid = uid [unOrganizationKey o, "txn", tKey]
      posted = if tStatus == "sent" then Just (fromMaybe (addUTCTime (3 * 3600) tCreated) tPosted) else Nothing
  insertKey
    (TxnKey tid)
    Txn
      { txnOrgId = o
      , txnAccountId = AccountKey tAccount
      , txnCounterpartyId = CounterpartyKey <$> tCp
      , txnCounterpartyName = tName
      , txnAmountCents = tAmount
      , txnKind = tKind
      , txnRail = tRail
      , txnStatus = tStatus
      , txnCreatedAt = tCreated
      , txnPostedAt = posted
      , txnEstimatedDeliveryDate = Just (fromMaybe (addUTCTime (6 * 3600) tCreated) tEta)
      , txnFailedAt = Nothing
      , txnReasonForFailure = Nothing
      , txnBankDescription = Just tMemo
      , txnExternalMemo = Just tMemo
      , txnNote = Nothing
      , txnTrackingNumber = Nothing
      , txnObligationId = Nothing
      , txnInitiatedBy = if tRail == "wire_drawdown" then "provider" else "customer"
      , txnResourceVersion = 1
      , txnFieldVersions = JSONB mempty
      , txnSource = "simulation"
      }
  insert_ (StatusHistory (TxnKey tid) o Nothing tStatus 1 (fromMaybe tCreated posted) Nothing)
  pure tid

sent, pending :: Text -> Text -> Maybe Text -> Text -> Cents -> Text -> Text -> UTCTime -> Text -> T
sent key acct c name amt kind rail created memo = T key acct c name amt kind rail "sent" created Nothing Nothing memo
pending key acct c name amt kind rail created memo = T key acct c name amt kind rail "pending" created Nothing Nothing memo

authorization :: OrganizationId -> Text -> Text -> Text -> Cents -> UTCTime -> DB ()
authorization o key cpId acct limit at =
  insertKey
    (DrawdownAuthorizationKey (uid [unOrganizationKey o, "auth", key]))
    (DrawdownAuthorization o (CounterpartyKey cpId) (AccountKey acct) limit limit at)

-- Hand-crafted demo customers ----------------------------------------------------

halcyon :: DB ()
halcyon = do
  o <- org "halcyon" "Halcyon Robotics, Inc." "Hardware" "Series A warehouse-robotics company, 38 employees. Payroll runs through a provider that funds by wire drawdown."
  user "halcyon-priya" (Just o) "Priya Raman" "admin" "CFO"
  user "halcyon-marcus" (Just o) "Marcus Lee" "bookkeeper" "Accounting Manager"
  op <- account o "operating" "Operating" "checking" "4471" choice 1_486_210_00
  _ <- account o "reserve" "Reserve" "savings" "8820" column 2_500_000_00
  ledgerline <- cp o "ledgerline" "Ledgerline Payroll" "payroll_provider" (Just "7702")
  kestrel <- cp o "kestrel" "Kestrel Machining Co." "vendor" (Just "3318")
  brickyard <- cp o "brickyard" "Brickyard Properties LLC" "landlord" (Just "6604")
  delta <- cp o "delta" "Delta Precision Coatings" "vendor" (Just "1290")
  vantor <- cp o "vantor" "Vantor Sensorik GmbH" "vendor" (Just "DE44")
  -- Recurring rent: same amount on the 1st of each month (must NOT be flagged)
  forM_ [9, 10, 11, 12] $ \m ->
    txn o (sent ("rent-" <> tshow m) op (Just brickyard) "Brickyard Properties LLC" (-18_500_00) "externalTransfer" "ach" (d26 m 1 14 0) ("Rent " <> pad m <> "/2026 Suite 400"))
  -- Biweekly payroll drawdowns pulled by the provider
  forM_
    [ ("pr-1029", d26 10 28 15 0, -208_114_52, "PR-2026-10-29")
    , ("pr-1112", d26 11 11 15 0, -209_870_03, "PR-2026-11-12")
    , ("pr-1126", d26 11 25 15 0, -211_392_88, "PR-2026-11-26")
    ]
    $ \(k, at, amt, ref) -> txn o (sent k op (Just ledgerline) "Ledgerline Payroll" amt "exogenousWireDrawdown" "wire_drawdown" at (ref <> " payroll funding"))
  -- Earlier Kestrel invoices by wire
  _ <- txn o (sent "kestrel-2187" op (Just kestrel) "Kestrel Machining Co." (-36_900_00) "outgoingPayment" "domestic_wire" (d26 10 20 17 0) "INV-2187 machined chassis parts")
  _ <- txn o (sent "kestrel-2209" op (Just kestrel) "Kestrel Machining Co." (-41_120_00) "outgoingPayment" "domestic_wire" (d26 11 18 17 0) "INV-2209 machined chassis parts")
  -- Two Delta invoices for the same amount with different invoice numbers (must NOT be flagged)
  _ <- txn o (sent "delta-0412" op (Just delta) "Delta Precision Coatings" (-6_450_00) "externalTransfer" "ach" (d26 12 2 16 0) "INV-D-0412 anodizing batch 31")
  _ <- txn o (sent "delta-0419" op (Just delta) "Delta Precision Coatings" (-6_450_00) "externalTransfer" "ach" (d26 12 5 16 0) "INV-D-0419 anodizing batch 32")
  _ <- txn o (sent "vantor-77" op (Just vantor) "Vantor Sensorik GmbH" (-22_740_00) "outgoingPayment" "international_wire" (d26 12 3 13 0) "PO-H-0077 lidar modules") {tPosted = Just (d26 12 4 10 0)}
  _ <- txn o (sent "in-1" op Nothing "Northbeam Fulfillment" 184_000_00 "externalTransfer" "ach" (d26 11 20 18 0) "Invoice payment")
  _ <- txn o (sent "in-2" op Nothing "Cardinal Grocers Distribution" 96_500_00 "externalTransfer" "ach" (d26 12 4 18 0) "Invoice payment")
  -- In flight when the demo starts
  _ <- txn o (pending "kestrel-2231" op (Just kestrel) "Kestrel Machining Co." (-48_250_00) "outgoingPayment" "domestic_wire" (d26 12 8 15 5) "INV-2231 machined chassis parts") {tEta = Just (d26 12 8 21 0)}
  obligation o "inv-2231" kestrel "bill" "INV-2231" "Kestrel invoice INV-2231 (chassis parts)" 48_250_00 (d26 12 10 23 0) Nothing
  obligation o "pr-1210" ledgerline "payroll_run" "PR-2026-12-10" "Payroll for Dec 10 (38 employees)" 212_480_17 (d26 12 10 14 0) (Just 38)
  obligation o "pr-1224" ledgerline "payroll_run" "PR-2026-12-24" "Payroll for Dec 24 (38 employees)" 214_912_40 (d26 12 24 14 0) (Just 38)
  obligation o "rent-01" brickyard "rent" "Rent 01/2027" "January rent, Suite 400" 18_500_00 (utc 2027 1 1 14 0) Nothing
  authorization o "ledgerline" ledgerline op 300_000_00 (d26 6 2 15 0)

fernway :: DB ()
fernway = do
  o <- org "fernway" "Fernway Goods Co." "Ecommerce" "Direct-to-consumer home goods brand. Pays an overseas manufacturer by international wire."
  user "fernway-daniel" (Just o) "Daniel Okafor" "admin" "Founder & CEO"
  op <- account o "operating" "Operating" "checking" "2093" choice 388_400_00
  brightway <- cp o "brightway" "Brightway Homewares Manufacturing Ltd." "vendor" (Just "HK21")
  forM_ [0 .. 4] $ \i ->
    txn o (sent ("payout-" <> tshow i) op Nothing "Storefront payouts" (Cents (800_000 + fromIntegral i * 73_100)) "externalTransfer" "ach" (d26 12 (i + 1) 12 0) "Storefront payout")
  _ <- txn o (sent "brightway-5480" op (Just brightway) "Brightway Homewares Manufacturing Ltd." (-28_960_00) "outgoingPayment" "international_wire" (d26 11 10 14 0) "PO-5480 production deposit")
  _ <- txn o (pending "brightway-5512" op (Just brightway) "Brightway Homewares Manufacturing Ltd." (-31_780_00) "outgoingPayment" "international_wire" (d26 12 8 14 30) "PO-5512 production deposit") {tEta = Just (d26 12 9 15 0)}
  obligation o "po-5512" brightway "bill" "PO-5512" "Production deposit PO-5512 (holiday restock slot)" 31_780_00 (d26 12 11 9 0) Nothing

tallgrass :: DB ()
tallgrass = do
  o <- org "tallgrass" "Tallgrass Studio LLC" "Agency" "Twelve-person brand design studio. Pays some vendors by mailed check and contractors by ACH."
  user "tallgrass-rosa" (Just o) "Rosa Delgado" "admin" "Managing Partner"
  op <- account o "operating" "Operating" "checking" "5530" choice 214_900_00
  morrow <- cp o "morrow" "Morrow Print Works" "vendor" Nothing
  jun <- cp o "jun" "Jun Park" "contractor" (Just "8841")
  -- Biweekly contractor payments of identical amounts (must NOT be flagged)
  forM_ (zip [0 :: Int ..] [d26 10 31 15 0, d26 11 14 15 0, d26 11 28 15 0]) $ \(i, at) ->
    txn o (sent ("jun-" <> tshow i) op (Just jun) "Jun Park" (-3_200_00) "externalTransfer" "ach" at "Contract design services")
  _ <- txn o (pending "morrow-0877" op (Just morrow) "Morrow Print Works" (-4_860_00) "outgoingPayment" "check" (d26 12 8 15 0) "INV-0877 letterpress run") {tEta = Just (d26 12 12 18 0)}
  obligation o "inv-0877" morrow "bill" "INV-0877" "Morrow invoice INV-0877 (letterpress run)" 4_860_00 (d26 12 15 18 0) Nothing

orbital :: DB ()
orbital = do
  o <- org "orbital" "Orbital Bio, Inc." "Life science" "Preclinical biotech. All accounts are held at Column N.A., so this incident does not affect it."
  user "orbital-ines" (Just o) "Ines Carvalho" "admin" "VP Finance"
  op <- account o "operating" "Operating" "checking" "9012" column 6_120_000_00
  cro <- cp o "cro" "Larkspur Contract Research" "vendor" (Just "4410")
  _ <- txn o (sent "cro-0" op (Just cro) "Larkspur Contract Research" (-142_000_00) "outgoingPayment" "domestic_wire" (d26 11 10 15 0) "SOW-12 study milestone 2")
  _ <- txn o (pending "cro-1" op (Just cro) "Larkspur Contract Research" (-142_000_00) "outgoingPayment" "domestic_wire" (d26 12 8 15 30) "SOW-12 study milestone 3") {tEta = Just (d26 12 8 21 0)}
  pure ()

marrow :: DB ()
marrow = do
  o <- org "marrow" "Marrow & Pine Capital I, L.P." "VC fund" "Seed-stage venture fund collecting a capital call by incoming wire."
  user "marrow-eli" (Just o) "Eli Hartmann" "admin" "Fund CFO"
  op <- account o "capital" "Capital Account" "checking" "6178" choice 3_850_000_00
  _ <- txn o (pending "lp-call-4" op Nothing "Ashgrove Family Office" 1_500_000_00 "incomingDomesticWire" "domestic_wire" (d26 12 8 15 20) "Capital call #4") {tEta = Just (d26 12 8 20 0)}
  pure ()

-- Background population ---------------------------------------------------------

-- | Small, fixed PRNG (xorshift64*), so the synthetic population is
-- identical on every machine and library version.
newtype Rng = Rng (IORef Word64)

nextW :: Rng -> DB Word64
nextW (Rng ref) = liftIO $ atomicModifyIORef' ref $ \x0 ->
  let x1 = x0 `xor` (x0 `shiftR` 12)
      x2 = x1 `xor` (x1 `shiftL` 25)
      x3 = x2 `xor` (x2 `shiftR` 27)
   in (x3, x3 * 2685821657736338717)

range :: Rng -> Int -> Int -> DB Int
range g lo hi = (\w -> lo + fromIntegral (w `mod` fromIntegral (hi - lo + 1))) <$> nextW g

chance :: Rng -> Double -> DB Bool
chance g p = (\w -> fromIntegral (w .&. 0xFFFFFF) / 16777216 < p) <$> nextW g

backgroundNames :: [(Text, Text)]
backgroundNames =
  [ ("Bluefin Analytics", "SaaS"), ("Cinder & Oak Coffee Roasters", "Food & beverage"), ("Quarry Health", "Healthcare")
  , ("Lumen Freight", "Logistics"), ("Saltmarsh Media", "Media"), ("Parallax Security", "SaaS")
  , ("Hollow Pine Outfitters", "Ecommerce"), ("Kite Legal Tech", "SaaS"), ("Copperline Energy", "Climate")
  , ("Glasshouse Labs", "Life science"), ("Meridian Tutoring", "Education"), ("Basalt Construction Supply", "Construction")
  , ("Nimbus Ops", "SaaS"), ("Fieldnote Studio", "Agency"), ("Ridgeback Biotech", "Life science")
  , ("Tidewater Logistics", "Logistics"), ("Alder Street Bakery", "Food & beverage"), ("Sparrow Robotics", "Hardware")
  ]

vendors :: [Text]
vendors = ["Summit Components", "Graylock Supply", "Pinecrest Software", "Harborline Partners", "Atlas Fabrication", "Bright Line Legal", "Corbel Engineering", "Mesa Packaging"]

generated :: DB ()
generated = do
  g <- Rng <$> liftIO (newIORef 0x9E3779B97F4A7C15)
  forM_ (zip [0 :: Int ..] backgroundNames) $ \(i, (name, industry)) -> do
    let key = "gen-" <> (if i < 10 then "0" else "") <> tshow i
    o <- org key name industry "Synthetic background customer."
    user (key <> "-admin") (Just o) "Account Admin" "admin" "Admin"
    onChoice <- chance g 0.7
    last4 <- tshow <$> range g 1000 9999
    opening <- range g 150_000 4_000_000
    op <- account o "operating" "Operating" "checking" last4 (if onChoice then choice else column) (Cents (fromIntegral opening * 100))
    vi <- range g 0 (length vendors - 1)
    let vendor = vendors !! vi
    v <- cp o "vendor" vendor "vendor" (Just "0000")
    amt <- range g 2_000_00 95_000_00
    invNo <- range g 1000 9999
    hour <- range g 13 15
    minute <- range g 0 59
    let created = d26 12 8 hour minute
        ref = "INV-" <> tshow invNo
    _ <- txn o (pending "wire-1" op (Just v) vendor (Cents (negate (fromIntegral amt))) "outgoingPayment" "domestic_wire" created (ref <> " services")) {tEta = Just (addUTCTime (6 * 3600) created)}
    dueDay <- range g 10 16
    obligation o "bill-1" v "bill" ref (vendor <> " invoice " <> ref) (Cents (fromIntegral amt)) (d26 12 dueDay 22 0) Nothing
    hasIntl <- chance g 0.35
    when hasIntl $ do
      intl <- cp o "intl" "Overseas supplier" "vendor" (Just "0000")
      iamt <- range g 5_000_00 60_000_00
      po <- range g 1000 9999
      () <$ txn o (pending "intl-1" op (Just intl) "Overseas supplier" (Cents (negate (fromIntegral iamt))) "outgoingPayment" "international_wire" created ("PO-" <> tshow po)) {tEta = Just (addUTCTime (26 * 3600) created)}
    hasPayroll <- chance g 0.45
    when hasPayroll $ do
      provider <- cp o "payroll" "Ledgerline Payroll" "payroll_provider" (Just "0000")
      headcount <- range g 6 60
      perHead <- range g 4_000_00 7_000_00
      let pay = Cents (fromIntegral (perHead * headcount))
      obligation o "pr-1210" provider "payroll_run" "PR-2026-12-10" ("Payroll for Dec 10 (" <> tshow headcount <> " employees)") pay (d26 12 10 14 0) (Just headcount)
      authorization o "payroll" provider op (pay * 2) (d26 5 1 15 0)
    small <- range g 500_00 9_000_00
    smallInv <- range g 1000 9999
    () <$ txn o (sent "ach-1" op (Just v) vendor (Cents (negate (fromIntegral small))) "externalTransfer" "ach" (d26 12 3 16 0) ("INV-" <> tshow smallInv))

tshow :: Show a => a -> Text
tshow = T.pack . show

pad :: Int -> Text
pad n = if n < 10 then "0" <> tshow n else tshow n
