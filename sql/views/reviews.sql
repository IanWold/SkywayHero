-- Reviews that haven't been deleted.
-- Views are dropped and created on every migrate: Postgres fixes a view's column
-- list when it is created, so it wouldn't pick up a migration's table changes.

drop view if exists data.live_reviews;
create view data.live_reviews with (security_invoker = true) as
  select * from data.reviews where deleted_at is null;
