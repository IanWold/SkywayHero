-- 0012: health check
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- When sql/code.sql last ran to the end, for /health (sql/api/health/health.sql): the
-- database is healthy once it has migrated since it started. One row, stamped at the
-- end of code.sql, inside migrate's transaction, so only a migrate that commits counts.
create table private.health (
  only_row     boolean primary key default true check (only_row),
  migrated_at  timestamptz not null
);

insert into private.health (migrated_at) values ('-infinity');
