#!/bin/bash
# Brings the database up to date, in one transaction:
#   1. drop the plain views and row-level security policies in schema data
#      (code.sql re-creates them), so a migration can change any column they use
#   2. every migration in sql/migrations/ not yet recorded in private.schema_migrations,
#      in file-name order, each recorded with a checksum of its contents
#   3. all of sql/code.sql (functions, views, triggers, policies, grants, jobs)
# If anything fails, everything rolls back: the old schema and the old code stay.
#
# Runs inside the db container (installed as /usr/local/bin/migrate): on first
# start (initdb.sh), on every start (db-start.sh) and from scripts/apply.
set -euo pipefail
shopt -s nullglob

SQL_DIR="${SQL_DIR:-/sql}"
psql=(psql -X -q -v ON_ERROR_STOP=1 -o /dev/null
      --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-postgres}")

# The tracking table has to exist before the first migration runs.
"${psql[@]}" <<'SQL'
set client_min_messages = warning;
create schema if not exists private;
create table if not exists private.schema_migrations (
  version     text primary key,           -- file name without .sql
  checksum    text not null,              -- md5 of the file when it was applied
  applied_at  timestamptz not null default now()
);
SQL

plan() {
  echo 'begin;'
  echo 'set local client_min_messages = warning;'
  # one migrate at a time (two replicas of a deploy starting together, say)
  echo "select pg_advisory_xact_lock(hashtext('skywayhero.migrate'));"
  cat <<'SQL'
do $$
declare
  views text;
  p     record;
begin
  -- one statement, so views that depend on each other go together (no cascade:
  -- anything else depending on a plain view, like a materialized view, is an error)
  select string_agg(c.oid::regclass::text, ', ') into views
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'data' and c.relkind = 'v';
  if views is not null then
    execute 'drop view ' || views;
  end if;
  for p in select * from pg_policies where schemaname = 'data' loop
    execute format('drop policy %I on %I.%I', p.policyname, p.schemaname, p.tablename);
  end loop;
end $$;
SQL
  for f in "$SQL_DIR"/migrations/*.sql; do
    v="$(basename "$f" .sql)"
    if ! [[ "$v" =~ ^[0-9]{4}_[a-z0-9_]+$ ]]; then
      echo "migrate: bad migration name '$v.sql' (want 0002_short_description.sql)" >&2
      exit 1
    fi
    sum="$(md5sum "$f" | cut -c1-32)"
    cat <<SQL
select exists (select 1 from private.schema_migrations where version = '$v') as done,
       exists (select 1 from private.schema_migrations where version = '$v' and checksum <> '$sum') as edited
\gset
\if :edited
  do \$\$ begin raise exception 'migration $v.sql was edited after it was applied. Put the change in a new migration (and restore the file).'; end \$\$;
\elif :done
\else
  \echo migrate: applying $v
  \i $f
  insert into private.schema_migrations (version, checksum) values ('$v', '$sum');
\endif
SQL
  done
  echo "\\i $SQL_DIR/code.sql"
  echo 'commit;'
}

script="$(plan)"
"${psql[@]}" <<<"$script"
echo "migrate: up to date"
