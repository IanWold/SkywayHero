-- Both directions of every skyway link, for the route finder and a building's
-- neighbours. Views are dropped and created on every migrate: Postgres fixes a
-- view's column list when it is created, so it wouldn't pick up a migration's
-- table changes.

drop view if exists data.walk_edges;
create view data.walk_edges with (security_invoker = true) as
  select id as link_id, a_id as from_id, b_id as to_id, walk_seconds, crossing, closed_until from data.skyway_links
  union all
  select id, b_id, a_id, walk_seconds, crossing, closed_until from data.skyway_links;

-- Every node of the skyway graph, buildings and junctions, and where it is. Data
-- files find a link's ends here by slug (a junction's ends in -junction, and a
-- building's never does).
drop view if exists data.skyway_spots;
create view data.skyway_spots with (security_invoker = true) as
  select id, slug, lat, lon, true as is_building from data.buildings
  union all
  select id, slug, lat, lon, false from data.junctions;
