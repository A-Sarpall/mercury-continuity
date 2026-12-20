#!/usr/bin/env bash
# Project-local PostgreSQL 16 cluster (no system service). Usage: scripts/db.sh start|stop|status|reset
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PGBIN="${PGBIN:-$(brew --prefix postgresql@16 2>/dev/null)/bin}"
DATA="$ROOT/.pgdata"
PORT="${PGPORT:-54329}"
LOG="$DATA/server.log"

init() {
  "$PGBIN/initdb" -D "$DATA" -U continuity --auth=trust -E UTF8 >/dev/null
  echo "port = $PORT" >> "$DATA/postgresql.conf"
  echo "listen_addresses = 'localhost'" >> "$DATA/postgresql.conf"
}

case "${1:-status}" in
  start)
    [ -d "$DATA" ] || init
    "$PGBIN/pg_ctl" -D "$DATA" -l "$LOG" -w status >/dev/null 2>&1 || "$PGBIN/pg_ctl" -D "$DATA" -l "$LOG" -w start >/dev/null
    for db in continuity continuity_test; do
      "$PGBIN/psql" -h localhost -p "$PORT" -U continuity -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='$db'" | grep -q 1 \
        || "$PGBIN/createdb" -h localhost -p "$PORT" -U continuity "$db"
    done
    echo "postgres running on localhost:$PORT (databases: continuity, continuity_test)";;
  stop) "$PGBIN/pg_ctl" -D "$DATA" -w stop;;
  status) "$PGBIN/pg_ctl" -D "$DATA" status;;
  reset) "$PGBIN/pg_ctl" -D "$DATA" -w stop 2>/dev/null || true; rm -rf "$DATA"; "$0" start;;
  *) echo "usage: $0 start|stop|status|reset"; exit 1;;
esac
