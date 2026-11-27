#!/bin/bash
# Entrypoint of the db image. Starts Postgres through the official entrypoint
# (which creates the database on first start, see initdb.sh), then runs migrate
# once Postgres accepts connections: pending migrations, then sql/code.sql, in one
# transaction. So a deploy with new SQL is live as soon as the database restarts.
# Set APPLY_SQL_ON_START=false to skip it.
set -uo pipefail

# Anything other than the server (e.g. a replica's clone-then-start command): hand over.
if [ "${1:-}" != "postgres" ]; then
  exec docker-entrypoint.sh "$@"
fi

docker-entrypoint.sh "$@" &
pid=$!
# Docker (STOPSIGNAL SIGINT, inherited from the postgres image) and Railway (SIGTERM)
# both get a "fast" shutdown: a SIGTERM to Postgres would wait for every client
# (PostgREST keeps a connection pool open) to disconnect first.
trap 'kill -INT "$pid" 2>/dev/null' TERM INT

if [ "${APPLY_SQL_ON_START:-true}" = "true" ]; then
  (
    user="${POSTGRES_USER:-postgres}"
    # TCP answers only once the real server is up (the first-start init server is socket-only)
    until pg_isready -q -h 127.0.0.1 -U "$user"; do
      kill -0 "$pid" 2>/dev/null || exit 0
      sleep 1
    done
    if ! migrate; then
      echo "db-start: migrate FAILED; the previous schema and code are still in place" >&2
    fi
  ) &
fi

wait "$pid"   # returns early when a signal arrives...
wait "$pid"   # ...so wait for Postgres to finish shutting down
