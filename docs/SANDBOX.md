# Mercury sandbox integration (read-only)

Continuity can read accounts, balances and transactions from **Mercury's sandbox** and map them into
its own domain model. The purpose is to show that Continuity's transaction model matches Mercury's
documented API. It is not a way to run Continuity on real accounts.

The incident simulation does not need this. Everything else works with no credentials.

## What it does

```
continuity-sandbox check    # fetch + validate + print a mapping report. Writes nothing.
continuity-sandbox import   # the same, then write a labelled read-only organization into the LOCAL database
```

1. `GET /accounts` and `GET /transactions` on `https://api-sandbox.mercury.com/api/v1`. Results are
   paginated with Mercury's cursor (`page.nextPage` → `start_after`), 500 per page, oldest first.
2. Every record is validated against the documented schema ([RESEARCH.md §5](RESEARCH.md)):
   - amounts must be whole cents (`multipleOf 0.01`) and are converted exactly, without floating point
   - status must be one of Mercury's six
   - required fields must be present
   - account status and type must be documented values

   A record that fails stops the run with a clear error. Records are never silently repaired.
3. The importer maps records into Continuity's tables, using the same rail derivation as webhook
   ingestion, and prints:
   - **balances:** Mercury's current and available balances next to what Continuity derives
   - **rails:** counts per payment method
   - **skipped:** each skipped record and why (non-Mercury accounts, archived accounts, orphaned transactions)
   - **limitations:** see below
4. `import` replaces the organization `mercury-sandbox` (persona **Sandbox Viewer**) in your local
   database. Every imported transaction carries `source = mercury_sandbox`. The UI marks imported
   data with a banner and "Sandbox import" chips, and the disclosure bar changes to say the data came
   from Mercury's sandbox.

The duplicate-payment detector runs on imported data the same way it does on simulated data.

## Safety

| Rule | How it's enforced |
|---|---|
| Never initiate payments | `Continuity.Mercury.Client` contains one request function, which hard-codes `GET`; nothing else is exported. The tests assert that the mock server only ever received `GET` |
| Never connect to production | `mkConfig` accepts only the sandbox URL, or a loopback URL for tests. Any URL containing `api.mercury.com` is refused (tested). Mercury also rejects production tokens in the sandbox |
| Credentials stay on the backend | Only the `continuity-sandbox` CLI reads `MERCURY_SANDBOX_TOKEN`. The web API never reads it, and no API route can trigger an import |
| Never expose the token through the public demo | The CLI refuses to run when `CONTINUITY_PUBLIC_DEMO` is set, and refuses to import into a non-local database. The hosted demo never has the token or the data |
| Never log the token | The token type's `Show` instance prints `<redacted>` (tested). Error messages never include the request, which carries the `Authorization` header |
| Never commit credentials | `.env` is gitignored; `.env.example` lists only the variable name |

## Create a sandbox token

You do this yourself; never paste the token into a chat, an issue, or a commit.

1. Sign up for a sandbox account at https://sandbox.mercury.com/signup. Sandbox accounts skip
   onboarding and come with dummy organizations, accounts and transactions.
2. In the sandbox dashboard, open **Settings → API Tokens** and create a token. Choose
   **read-only** access: Continuity only reads, and Mercury's docs say read-only tokens don't need an
   IP allowlist. Tokens made in production don't work in the sandbox, and vice versa.
3. Copy the token once. Mercury shows it only at creation.

## Add it to your local environment

From the repository root:

```bash
cp -n .env.example .env                  # .env is gitignored; check with: git check-ignore .env
# open .env in an editor and set:
#   MERCURY_SANDBOX_TOKEN=<the token you created>
set -a; source .env; set +a              # export it into this shell only
cd api
cabal run continuity-sandbox -- check    # read and validate; writes nothing
cabal run continuity-sandbox -- import   # write into the local database
```

Then open http://localhost:5173 and pick **Sandbox Viewer** from the persona menu.
**Simulation → Reset** removes the imported organization; run `import` again to restore it.

When you no longer need the token, delete it in the sandbox dashboard.

## Limitations

These come from what Mercury's public API exposes, not from the adapter.

| Missing from the public API | Consequence in Continuity |
|---|---|
| **The partner bank holding each account** | Imported accounts are attributed to an explicit `unattributed` bank, so **no incident can claim them** and impact is never computed. Mercury would know this internally |
| **Webhooks in the sandbox** ("currently not available in the sandbox environment") | Imported data is a snapshot. Live updates would need webhooks (production only) or polling the Events API, which is unverified in the sandbox |
| Processor-level status inside the partner bank | A pending payment can't be told apart from a payment *stuck* at the bank |
| Obligations (bills, payroll runs) | Duplicate checks on imported data use recipient, amount, timing and memo references, without the "same bill" signal |
| Holds behind `availableBalance` | Continuity derives the available balance as current balance plus pending debits. The report shows Mercury's figure beside it and says when they differ |

Other notes:
- Full account numbers are never stored, only the last four digits.
- Transactions with foreign-exchange details are imported at their USD amount and listed in the report.
- Transaction kinds outside the documented enum are accepted and listed, in case Mercury adds new ones.

## Tests (no network, no token)

`api/test/MercurySpec.hs` (20 examples) uses documented-shape fixtures with synthetic values
(`api/test/fixtures/sandbox/`) and a mock HTTP server on loopback:

- **Decoding:** exact cents; sub-cent amounts, unknown statuses and missing fields are rejected.
- **Mapping:**
  - skipped accounts and transactions, with reasons
  - rail derivation
  - balance back-derivation and the available-balance comparison
  - `source` labelling
- **Client:**
  - follows cursors
  - sends `Bearer` auth
  - only ever sends GET
  - 401 is not retried
  - 429 is retried and recovers
  - 503 gives up after bounded retries
  - schema mismatches are reported
  - repeated cursors are refused
- **Safety:** production URL and arbitrary hosts refused; token redacted.
- **PostgreSQL:**
  - imports a labelled org, and re-importing replaces it
  - a Choice incident never claims imported accounts
  - the duplicate detector flags the wire-then-ACH pattern in imported data

This was also checked end to end. The real `continuity-sandbox import` CLI was run against a local
mock server serving the same fixtures. It made exactly three GET requests and no others, and the
result was inspected in the UI.

**Not yet verified against the live sandbox,** because that needs your token. After you run `check`,
the first thing to look at is whether real sandbox responses pass validation unchanged.
