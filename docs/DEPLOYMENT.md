# Deployment

**Status: live, on free tiers only** (deployed 2027-01-01 with the owner's approval).

| Piece | Where |
|---|---|
| Frontend | https://mercury-continuity.vercel.app (Vercel Hobby) |
| API | https://continuity-api-fbru.onrender.com/api/health (Render free web service, Virginia) |
| Database | Neon free plan, Postgres 18, AWS us-east-1 (direct, unpooled connection) |
| Image | `ghcr.io/a-sarpall/continuity-api`, built and smoke-tested by `.github/workflows/image.yml` |

No Mercury credentials exist in any hosted environment; the API refuses to start in public mode if
`MERCURY_SANDBOX_TOKEN` is set.

Goal: a recruiter opens one URL and is inside the product within seconds. There is no login, no
credentials and no payment information, and nothing one visitor does can affect another.

## Recommended architecture

```
 Browser ──► Vercel (static React build)          free Hobby plan, global CDN
    │
    └─ fetch, CORS ──► Render web service           free plan, Docker image pulled from GHCR
                          continuity-api (Haskell)  one instance, 512 MB, sleeps after 15 min idle
                               │
                               └─ TLS ──► Neon Postgres   free plan, scales to zero after 5 min
                                           public.demo_world   registry of visitor worlds
                                           w_<id> × N          one schema per visitor
```

| Layer | Choice | Why | Rejected alternatives |
|---|---|---|---|
| Frontend | **Vercel** (Hobby) | Static files on a CDN, so the page appears immediately even while the API sleeps. That is what makes a "waking the server" message possible | Serving the SPA from the Haskell server: one service, but a sleeping server then means a blank tab for up to a minute |
| API | **Render** free web service, **prebuilt image** | Runs a Docker image; a free tier that sleeps rather than expires; health checks; env-var secrets | **Koyeb** free: 512 MB but 0.1 vCPU, one service, Frankfurt/Washington only. A reasonable fallback; the same image runs there. Other hosts were not evaluated |
| Database | **Neon** free | Postgres 16, scales to zero (no cost at idle), 1 GB per project, no expiry | **Supabase** free: fine Postgres, but projects *pause after a week of low activity* and must be restored by hand, which is wrong for a link sent to a recruiter. **Render Postgres** free: expires after 30 days |

Free-tier terms change. Figures here were checked on 2026-12-20 and should be re-checked when
deploying: Render ([cold starts and free limits](https://render.com/articles/do-render-apps-sleep-or-have-cold-starts), [FAQ](https://render.com/docs/faq)),
Neon ([free plan limits](https://neon.com/faqs/free-plan-limits-and-quotas)),
Supabase ([pausing](https://supabase.com/kb/faqs/platform/free-project-pausing)),
Koyeb ([instances](https://www.koyeb.com/docs/reference/instances)),
Vercel ([limits](https://vercel.com/docs/limits), [terms: Hobby is personal / non-commercial](https://vercel.com/legal/terms)).

**Expected cost: $0.** No paid plan, add-on, or custom domain is needed. If any provider asks for a
card at sign-up, stop and confirm with the owner first.

## Each concern, and how it is handled

### Compile time and memory
GHC needs several GB of RAM and roughly 10–20 minutes to build this project from scratch. Render's
free instance has 512 MB, so **the host never compiles**:

- `api/Dockerfile` is a multi-stage build. The `haskell:9.10.3-bookworm` image compiles; the runtime
  is `debian:bookworm-slim` with `libpq5` and `libgmp10`, a stripped binary, and a non-root user.
- `.github/workflows/image.yml` builds it on GitHub's runners and pushes it to GHCR. It runs only on
  manual dispatch. Render pulls the image.
- `api/cabal.project.freeze` pins every dependency to the versions tested locally.
- Runtime memory is capped at `GHCRTS=-M380m`, leaving headroom in 512 MB. The API idles at tens
  of MB.

**Not yet verified:** Docker isn't installed on the development machine, so the image has not been
built. The first CI run is the first real build. Check that the build image's tag still exists and
that its Debian release matches the runtime image's.

### Cold starts
- Render free spins the API down after 15 idle minutes, and waking takes about a minute. Neon's
  compute suspends after 5 idle minutes, and waking adds well under a second.
- The frontend loads instantly from Vercel. `WorldGate` calls `/api/health` (which never touches the
  database) and, after 1.5 s, shows *"Waking the demo server… free hosting sleeps when idle, so the
  first visit can take up to a minute."* It retries for about two minutes before offering
  "Try again".
- The demo is not kept warm. A keep-alive ping would burn free instance hours and is against the
  spirit of the free tier. If a recruiter visit is scheduled, the owner can open the URL a minute
  beforehand.

### Data isolation and "one visitor modifying another's simulation"
This was the main design problem. Locally there is one shared world; in public mode
(`CONTINUITY_PUBLIC_DEMO=1`) **every visitor gets a private world** ([`Continuity.World`](../api/src/Continuity/World.hs)):

1. On first load the frontend calls `POST /api/worlds`. The server creates `w_<id>`, a Postgres schema
   holding the full table set, and seeds it with the synthetic customers. This takes about 0.1 s and
   about 0.5 MB.
2. The id is 128 random bits from the system CSPRNG, issued by the server. The client never chooses
   it. It is kept in `localStorage` and sent as `X-Demo-World`.
3. Each request runs in one transaction:
   - It looks up the world in `public.demo_world` with `FOR KEY SHARE`, so the world can't be dropped
     mid-request.
   - It runs `SET LOCAL search_path TO w_<id>`.
   - It then runs the unchanged domain code. No domain code names a schema.
4. Ids are validated (`w_` + 32 lowercase hex) before they appear in any identifier. Malformed ids
   get 400, unknown or expired ones get 410, and the frontend then quietly creates a fresh world and
   reloads.
5. Writes take a per-world advisory lock, so visitors never wait on each other. **Reset** rebuilds only
   the visitor's own schema.

Tests: `WorldSpec` checks two worlds diverging while `public` stays untouched; that injection-shaped
ids are rejected; eviction; idle expiry; and the HTTP contract (400 / 410 / per-world scoping /
webhook route disabled). It was also verified in two separate browsers against a local public-mode
build: one visitor's outage and reset did not affect the other, and an evicted world was replaced
transparently.

The ids are not secrets in any meaningful sense. They protect a synthetic sandbox, not data. A
visitor who shares their id shares their simulation, which is harmless.

### Preventing unbounded database growth
| Bound | Value | Enforced in |
|---|---|---|
| Live worlds | 150 (`CONTINUITY_MAX_WORLDS`); creating one past the cap evicts the least recently used | `World.createWorld` |
| Idle lifetime | 120 minutes (`CONTINUITY_WORLD_IDLE_MINUTES`); idle worlds are dropped at the next creation | `World.evict` |
| Payments per world | 2,000 (the seed has a few hundred) | `Actions.sendPayment` (429) |
| Incidents / updates per world | 25 / 300 | `Actions.createIncident`, `publishUpdate` |

A fresh world is about 0.5 MB, and about 1.2 MB after the full scenario. So 150 worlds is at most
about 180 MB, well inside Neon's 1 GB, without relying on visitors behaving. The registry holds one
row per live world.

### Concurrent visitors and database connections
- There is one API instance with a pool of 5 connections (`CONTINUITY_DB_POOL`). Each request holds a
  connection only for its own transaction, typically a few milliseconds.
- Neon's direct endpoint allows far more connections than that, so the plain connection string is
  enough.
- The pooled (PgBouncer, transaction-mode) endpoint also works:
  - `SET LOCAL` and transaction-scoped advisory locks end with the transaction.
  - `postgresql-simple` doesn't use server-side prepared statements.
  - Schema DDL runs inside a transaction.
- The Haskell runtime handles thousands of concurrent requests on green threads. The free tier's
  0.1 CPU is the real limit. Dozens of simultaneous visitors are fine; hundreds would be slow, not
  broken.

### Rate limiting
[`Continuity.RateLimit`](../api/src/Continuity/RateLimit.hs) is an in-memory token bucket per client
(this is safe because there is exactly one instance):

| Bucket | Burst | Sustained |
|---|---|---|
| Reads | 480 | 8/s |
| Writes | 60 | 1/s |
| New worlds, per client | 20 | 1 per 30 s |
| New worlds, **all clients** | 60 | 2/min |

Clients are keyed by the first `X-Forwarded-For` address. Per-client limits are generous because
visitors from one office share an address. That header can be spoofed, so per-client
limits are about fairness, not security. The global world bucket, the world cap and the per-world
size caps are the real backstops: even a determined abuser can only churn other visitors' idle
worlds, not grow the database or reach real data. Responses are 429 with `Retry-After`. The tests
cover the per-client world limit.

### CORS
The browser calls the API directly (no Vercel proxy). That avoids Vercel's 120 s proxy timeout during
cold starts and the fair-use ambiguity around proxying. In public mode:

- Only `CONTINUITY_ALLOWED_ORIGINS` is allowed. It must be `https://`, or `http://localhost:` for a
  local check.
- Allowed methods are GET, POST and OPTIONS.
- Allowed headers are `Content-Type`, `X-Demo-User` and `X-Demo-World`.
- No cookies or credentials are used anywhere.

Every API response is `Cache-Control: no-store`. Without it, a cached 410 for an expired world
outlived its replacement during testing.

### Environment variables
| Where | Variable | Value |
|---|---|---|
| Render | `CONTINUITY_PUBLIC_DEMO` | `1` |
| Render | `DATABASE_URL` | Neon connection string (`sslmode=require`). Set in the dashboard only |
| Render | `CONTINUITY_ALLOWED_ORIGINS` | the Vercel production URL |
| Render | `CONTINUITY_DB_POOL`, `CONTINUITY_MAX_WORLDS`, `CONTINUITY_WORLD_IDLE_MINUTES` | 5, 150, 120 |
| Render | `CONTINUITY_WEBHOOK_SECRET` | generated; the webhook route is disabled in public mode anyway |
| Vercel | `VITE_PUBLIC_DEMO` | `1` |
| Vercel | `VITE_API_URL` | `https://<render-service>.onrender.com/api` |

The API **refuses to start** in public mode without `DATABASE_URL` or allowed origins, or if
`MERCURY_SANDBOX_TOKEN` is present. The sandbox CLI refuses to run when `CONTINUITY_PUBLIC_DEMO` is
set. **The hosted demo never contains imported sandbox data or the token.**

### Demo reset
- **Reset** in the Simulation panel rebuilds only the visitor's own world.
- Clearing site data, or idling past 2 hours, gets a fresh world.
- An operator-level reset is `DELETE FROM public.demo_world` followed by dropping the `w_%` schemas.
  Worlds are disposable by design.

### What public mode turns off
- The webhook route (`/api/webhooks/mercury`) returns 404. The simulator ingests events in-process,
  through the same `ingest` function.
- Server-side, the `public` schema holds only the registry. There is no shared world to tamper with.

## Steps to deploy (as done)

1. **Repository.** Pushed to GitHub. CI runs on push (`.github/workflows/ci.yml`).
2. **Build the image.** Actions → "API image" → Run workflow. It pushes to GHCR, then runs the image
   against a throwaway Postgres and checks health and world isolation. The package is public, so
   Render pulls it without a credential.
3. **Neon.** A free project in a US region; `neon init` wrote the connection strings to the
   git-ignored `.env.local`.
4. **Render.** A web service from the image (created through Render's API with the variables above;
   `render.yaml` describes the same service). Check that
   `https://<service>.onrender.com/api/health` returns `"publicDemo": true`. To ship a new image,
   run the image workflow, then trigger a deploy of the service.
5. **Vercel.** Import the repo with root directory `web`, set the two `VITE_` variables, and deploy.
   Then put the Vercel URL into Render's `CONTINUITY_ALLOWED_ORIGINS`.
6. **Smoke test.**
   - In two different browsers, start the guided demo. Confirm that their Simulation counters are
     independent.
   - Confirm the disclosure banner is visible.
   - Wait 20 minutes and confirm that the cold-start message appears and recovers.

## Verified locally

The public-mode API ran against a local Postgres database, and a public-mode production build of the
frontend was served from a different origin. The following were checked:

- startup refusals
- CORS
- world creation
- two-browser isolation
- per-visitor reset
- expired-world recovery
- `Cache-Control: no-store`

The backend suite includes `WorldSpec`.

## Verified on the hosted demo

`web/e2e/hosted.spec.ts` runs against the deployment:

```bash
cd web && HOSTED_URL=https://mercury-continuity.vercel.app \
  HOSTED_API=https://continuity-api-fbru.onrender.com/api npx playwright test
```

It checks, on the live site:
- a first-time visitor completes the whole guided demo (all eight steps, the pre-send warning, the
  duplicate confirmation, the ops cancellation), and the server counts one prevented double payment
- two visitors get separate worlds, and reset affects only your own
- an expired world is replaced without the visitor noticing
- the phone layout has no sideways scrolling and navigation opens in a drawer

Also checked by hand: health reports `publicDemo: true`; CORS allows only the Vercel origin; a
rate-limited visitor sees the introduction, a "busy" message and a retry button.

Cold start, measured on 2027-01-01 after 17 minutes without traffic (one sample): the introduction
was readable after 0.9 s, served from Vercel while the API slept, and the app was usable after
15 s. A warm health check took 0.5 s.
