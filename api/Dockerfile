# Continuity API: multi-stage build. GHC needs far more memory to compile than a
# free host provides, so this image is built in CI (.github/workflows/image.yml)
# and the host only runs the result.

# ---- build ---------------------------------------------------------------------
FROM haskell:9.10.3-bookworm AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq-dev pkg-config \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
# Dependencies first, so they're cached when only application code changes.
COPY cabal.project cabal.project.freeze continuity.cabal ./
RUN cabal update && cabal build --only-dependencies exe:continuity-api
COPY src ./src
COPY app ./app
COPY test ./test
RUN cabal build exe:continuity-api \
 && mkdir -p /out \
 && cp "$(cabal list-bin exe:continuity-api)" /out/continuity-api \
 && strip /out/continuity-api

# ---- runtime ---------------------------------------------------------------------
FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq5 libgmp10 ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 continuity
COPY --from=build /out/continuity-api /usr/local/bin/continuity-api
USER continuity
ENV PORT=8000 \
    CONTINUITY_PUBLIC_DEMO=1 \
    CONTINUITY_DB_POOL=5 \
    GHCRTS="-M380m"
EXPOSE 8000
CMD ["continuity-api"]
