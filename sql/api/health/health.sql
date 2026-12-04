-- GET /health  "ok" once the database has migrated since it started, so the deploy's
-- SQL is live and Caddy, PostgREST and Postgres all answer; 503 before that, or when
-- the migrate failed. Compose's healthcheck for the database, Railway's healthcheck for
-- Caddy and an uptime monitor all use it. It sets the status rather than raising an
-- error, so a check every few seconds doesn't fill the database's log.

create or replace function api.health() returns api."text/html"
language plpgsql stable security definer set search_path = '' as $$
begin
    if exists (select 1 from private.health where migrated_at > pg_postmaster_start_time()) then
        return 'ok';
    end if;
    perform internal.set_status(503);
    return 'The database hasn''t migrated since it started: look for "migrate FAILED" in its log.';
end $$;
