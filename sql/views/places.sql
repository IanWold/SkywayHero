-- Open businesses: the read path for pages (closed ones are soft-deleted).
-- Views are dropped and created on every migrate: Postgres fixes a view's column
-- list when it is created, so it wouldn't pick up a migration's table changes.

drop view if exists data.live_businesses;
create view data.live_businesses with (security_invoker = true) as
  select * from data.businesses where deleted_at is null;
