-- Everything that is re-created on every deploy: views, functions, HTML
-- components, endpoints, triggers, permissions and jobs. scripts/migrate.sh runs
-- it after any pending migrations, in the same transaction; PostgREST reloads at
-- the end (security/grants.sql). Tables live in sql/migrations/.
--
-- Order matters only because a `language sql` function is checked against what it
-- references when it is created: views and lib/ before components/ before api/.
-- A new file must be added here; scripts/apply warns about files that aren't.

\set ON_ERROR_STOP on
set client_min_messages = warning;

-- Views over the tables (schema data)
\ir views/skyway.sql
\ir views/places.sql
\ir views/reviews.sql

-- Utilities (schema internal; secrets.sql is schema private)
\ir lib/secrets.sql
\ir lib/html.sql
\ir lib/search.sql
\ir lib/http.sql
\ir lib/auth.sql
\ir lib/format.sql
\ir lib/skyway.sql
\ir lib/realtime.sql
\ir lib/events.sql
\ir lib/lunch.sql
\ir lib/mail.sql
\ir lib/audit.sql
\ir lib/telemetry.sql
\ir lib/suggestions.sql

-- HTML pieces shared by endpoints (schema internal)
\ir components/layout.sql
\ir components/forms.sql
\ir components/map.sql
\ir components/places.sql
\ir components/buildings.sql
\ir components/route.sql
\ir components/reviews.sql
\ir components/lunch.sql
\ir components/account.sql
\ir components/suggestions.sql

-- Endpoints (schema api), one folder per resource:
-- /rpc/<resource>_<action> is sql/api/<resource>/<action>.sql
\ir api/account/account.sql
\ir api/account/email_add.sql
\ir api/account/email_primary.sql
\ir api/account/email_remove.sql
\ir api/account/save.sql
\ir api/admin/admin.sql
\ir api/auth/login.sql
\ir api/auth/login_page.sql
\ir api/auth/logout.sql
\ir api/auth/signup.sql
\ir api/auth/signup_page.sql
\ir api/building/building.sql
\ir api/business/close.sql
\ir api/business/edit.sql
\ir api/business/save.sql
\ir api/health/health.sql
\ir api/help/help.sql
\ir api/home/home.sql
\ir api/lunch/body.sql
\ir api/lunch/cancel.sql
\ir api/lunch/create.sql
\ir api/lunch/decide.sql
\ir api/lunch/edit.sql
\ir api/lunch/home.sql
\ir api/lunch/invite.sql
\ir api/lunch/invite_matches.sql
\ir api/lunch/join.sql
\ir api/lunch/leave.sql
\ir api/lunch/lunch.sql
\ir api/lunch/reopen.sql
\ir api/lunch/set_preferences.sql
\ir api/lunch/set_start.sql
\ir api/lunch/update.sql
\ir api/lunch/vote.sql
\ir api/place/place.sql
\ir api/place/places.sql
\ir api/place/results.sql
\ir api/review/delete.sql
\ir api/review/reviews.sql
\ir api/review/save.sql
\ir api/route/route.sql
\ir api/stats/stats.sql
\ir api/suggestion/apply.sql
\ir api/suggestion/done.sql
\ir api/suggestion/new.sql
\ir api/suggestion/reject.sql
\ir api/suggestion/save.sql
\ir api/suggestion/suggestions.sql
\ir api/support/support.sql

-- Permissions and scheduled jobs
\ir security/policies.sql
\ir security/grants.sql
\ir jobs/schedule.sql

-- Last: the database has migrated, for /health (sql/api/health/health.sql). Inside
-- migrate's transaction, so it only commits along with everything above.
update private.health set migrated_at = now();
