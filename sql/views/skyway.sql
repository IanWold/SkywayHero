-- Both directions of every skyway link, for the route finder.
-- Views are dropped and created on every migrate: Postgres fixes a view's column
-- list when it is created, so it wouldn't pick up a migration's table changes.

drop view if exists data.walk_edges;
create view data.walk_edges with (security_invoker = true) as
  select id as link_id, a_id as from_id, b_id as to_id, walk_seconds, step_free from data.skyway_links
  union all
  select id, b_id, a_id, walk_seconds, step_free from data.skyway_links;
