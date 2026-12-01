-- 0004: telemetry
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- Calls and timing for every statement, so for every endpoint (sql/lib/telemetry.sql). It
-- only collects while it's in shared_preload_libraries (db/Dockerfile).
create extension if not exists pg_stat_statements schema public;

-- The endpoint counters, saved every hour: each row covers the time since the one before.
create table data.endpoint_stats (
  taken_at  timestamptz not null default now(),
  endpoint  text not null,                 -- the api function: 'home', 'lunch_vote'
  calls     bigint not null,
  total_ms  double precision not null,
  max_ms    double precision not null,
  primary key (taken_at, endpoint)
);

-- Log statements slower than half a second, without the values passed to them: a slow sign-in
-- would otherwise log its password. Database settings, so read replicas have them too.
alter database postgres set log_min_duration_statement = '500ms';
alter database postgres set log_parameter_max_length = 0;
