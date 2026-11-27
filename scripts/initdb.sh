#!/bin/bash
# Creates the database. Runs once, inside the db container, when its volume is
# first created: docker-compose.yml mounts this file into /docker-entrypoint-initdb.d
# and the sql/ folder at /sql.
set -euo pipefail

: "${JWT_SECRET:?JWT_SECRET must be set (run scripts/setup)}"
: "${AUTHENTICATOR_PASSWORD:?AUTHENTICATOR_PASSWORD must be set}"
: "${MERCURE_PUBLISHER_JWT_KEY:?MERCURE_PUBLISHER_JWT_KEY must be set}"

psql=(psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB")

# Let streaming replicas connect as `replicator` (docker-compose.replicas.yml).
# Harmless when no replicas run.
echo "host replication replicator all scram-sha-256" >> "$PGDATA/pg_hba.conf"

# Schema (sql/migrations) and code (sql/code.sql)
migrate

# Secrets and role passwords from .env. To rotate a secret later:
#   scripts/psql -c "update private.secrets set value = '...' where name = 'jwt'"
"${psql[@]}" -q \
  -v jwt="$JWT_SECRET" \
  -v auth_pw="$AUTHENTICATOR_PASSWORD" \
  -v repl_pw="${REPLICATION_PASSWORD:-replpass}" \
  -v mercure_key="$MERCURE_PUBLISHER_JWT_KEY" \
  -v mail_provider="${MAIL_PROVIDER:-mailpit}" \
  -v mail_from="${MAIL_FROM:-lunch@skywayhero.test}" \
  -v resend_key="${RESEND_API_KEY:-}" \
  -v app_origin="${APP_ORIGIN:-https://localhost}" \
  -v mercure_url="${MERCURE_URL:-http://caddy/.well-known/mercure}" <<'SQL'
alter role authenticator password :'auth_pw';
create role replicator with replication login password :'repl_pw';

insert into private.secrets (name, value) values
  ('jwt',             :'jwt'),
  ('mercure_key',     :'mercure_key'),   -- signs Mercure publisher tokens (sql/lib/realtime.sql)
  ('mail_provider',   :'mail_provider'), -- 'mailpit' (dev) or 'resend'
  ('mail_from',       :'mail_from'),
  ('resend',          :'resend_key'),
  ('app_origin',      :'app_origin'),    -- for links in emails
  ('mercure_url',     :'mercure_url');   -- where Postgres publishes to the Mercure hub
SQL

# Sample data. Set SEED=false in .env for an empty database.
if [ "${SEED:-true}" = "true" ]; then
  "${psql[@]}" -q -o /dev/null -f /sql/seed/sample.sql
fi
