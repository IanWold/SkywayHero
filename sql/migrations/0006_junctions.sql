-- 0006: junctions
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- The skyway graph's nodes: every building, and every junction. Buildings and
-- junctions share this one id space, so a skyway link can join either and the
-- route finder treats them alike. It holds only the ids; a trigger adds one for
-- each new building or junction (sql/lib/skyway.sql).
create table data.skyway_nodes (
  id  bigint generated always as identity primary key
);

-- Buildings keep their ids, which businesses, people, lunch plans and lunch events
-- refer to, and the counter carries on from the buildings' own.
insert into data.skyway_nodes (id) overriding system value
select id from data.buildings;

select setval(pg_get_serial_sequence('data.skyway_nodes', 'id'), coalesce(s.last_value, 1), s.last_value is not null)
  from pg_sequences s
 where s.schemaname = 'data' and s.sequencename = 'buildings_id_seq';

alter table data.buildings
  alter column id drop identity,
  add constraint buildings_id_fkey foreign key (id) references data.skyway_nodes on delete cascade,
  add constraint buildings_slug_not_junction check (slug !~ '-junction$');

-- A junction is a spot on the skyway that isn't a building: where a building opens
-- onto a tunnel or skyway partway along it, or where two of them meet. People never
-- see one by name; it's only where the map's lines meet and routes pass through.
-- Its slug is for data files, which find a link's ends by slug among buildings and
-- junctions together, so a junction's ends in -junction and a building's never does.
create table data.junctions (
  id    bigint primary key references data.skyway_nodes on delete cascade,
  slug  text not null unique check (slug ~ '^[a-z0-9-]+-junction$'),   -- 'city-hall-junction'
  lat   double precision not null,
  lon   double precision not null
);

-- A link joins two nodes: buildings, junctions or one of each.
alter table data.skyway_links
  drop constraint skyway_links_a_id_fkey,
  drop constraint skyway_links_b_id_fkey,
  add constraint skyway_links_a_id_fkey foreign key (a_id) references data.skyway_nodes on delete cascade,
  add constraint skyway_links_b_id_fkey foreign key (b_id) references data.skyway_nodes on delete cascade;

-- The route finder returns nodes now, not only buildings, so its columns are
-- renamed, and create or replace can't change a function's columns.
drop function if exists internal.walk_times(bigint, timestamptz);
drop function if exists internal.walk_path(bigint, bigint, timestamptz);
