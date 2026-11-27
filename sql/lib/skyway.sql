-- The skyway graph: walking times, opening hours, shortest paths.
-- Everything here is `stable` and read-only, so it also runs on read replicas.

create or replace function internal.distance_m(lat1 float8, lon1 float8, lat2 float8, lon2 float8) returns float8
language sql immutable as $$
  select sqrt(power((lon2 - lon1) * cos(radians((lat1 + lat2) / 2)) * 111320, 2)
            + power((lat2 - lat1) * 110540, 2))
$$;

-- Links are stored once, low id first. A link with no walk time gets one from
-- the buildings' coordinates: 1.2 m/s centre to centre, plus 30 s for doors and corners.
create or replace function internal.link_fill() returns trigger
language plpgsql as $$
declare
  t bigint;
begin
  if new.a_id > new.b_id then
    t := new.a_id; new.a_id := new.b_id; new.b_id := t;
  end if;
  if new.walk_seconds is null then
    select round(internal.distance_m(a.lat, a.lon, b.lat, b.lon) / 1.2 + 30)::int
      into new.walk_seconds
      from data.buildings a, data.buildings b
     where a.id = new.a_id and b.id = new.b_id;
  end if;
  return new;
end $$;

create or replace trigger skyway_links_fill
  before insert or update on data.skyway_links
  for each row execute function internal.link_fill();

-- Is the building's skyway level open at this moment? (null time = ignore hours)
create or replace function internal.is_open(b bigint, at_time timestamptz) returns boolean
language sql stable as $$
  select at_time is null
      or not exists (select 1 from data.building_hours bh where bh.building_id = b)
      or exists (
           select 1 from data.building_hours bh
            where bh.building_id = b
              and bh.dow = extract(dow from at_time at time zone 'America/Chicago')
              and (at_time at time zone 'America/Chicago')::time >= bh.opens
              and (at_time at time zone 'America/Chicago')::time <  bh.closes)
$$;

-- Dijkstra from one building to every reachable building. The graph is small
-- (a few hundred nodes at most), so plain arrays are fast enough and need no
-- temp tables, which read-only transactions and replicas don't allow.
create or replace function internal.walk_times(
  start_id        bigint,
  at_time         timestamptz default null,   -- skip buildings closed at this time
  step_free_only  boolean default false       -- skip links with stairs
) returns table (building_id bigint, seconds int, prev_id bigint, link_id bigint)
language plpgsql stable as $$
declare
  dist  int[]     := '{}';
  prev  bigint[]  := '{}';
  via   bigint[]  := '{}';
  seen  boolean[] := '{}';
  u     int;
  i     int;
  e     record;
begin
  if start_id is null then
    return;
  end if;
  dist[start_id::int] := 0;
  loop
    u := null;
    for i in array_lower(dist, 1) .. array_upper(dist, 1) loop
      if dist[i] is not null and seen[i] is not true and (u is null or dist[i] < dist[u]) then
        u := i;
      end if;
    end loop;
    exit when u is null;
    seen[u] := true;

    for e in
      select w.to_id::int as v, w.link_id as l, w.walk_seconds as s
        from data.walk_edges w
       where w.from_id = u
         and (w.step_free or not step_free_only)
         and internal.is_open(w.to_id, at_time)
    loop
      if dist[e.v] is null or dist[u] + e.s < dist[e.v] then
        dist[e.v] := dist[u] + e.s;
        prev[e.v] := u;
        via[e.v]  := e.l;
      end if;
    end loop;
  end loop;

  for i in array_lower(dist, 1) .. array_upper(dist, 1) loop
    if dist[i] is not null then
      building_id := i; seconds := dist[i]; prev_id := prev[i]; link_id := via[i];
      return next;
    end if;
  end loop;
end $$;

-- The shortest path as ordered steps: step 1 is the start (no link), each later
-- step is the building reached and the link used to get there.
create or replace function internal.walk_path(
  from_id         bigint,
  to_id           bigint,
  at_time         timestamptz default null,
  step_free_only  boolean default false
) returns table (step int, building_id bigint, link_id bigint, seconds int)
language sql stable as $$
  with recursive t as (
    select * from internal.walk_times(from_id, at_time, step_free_only)
  ), path as (
    select t.building_id, t.prev_id, t.link_id, t.seconds, 0 as depth
      from t where t.building_id = to_id
    union all
    select t.building_id, t.prev_id, t.link_id, t.seconds, path.depth + 1
      from t join path on t.building_id = path.prev_id
  )
  select (row_number() over (order by depth desc))::int, building_id, link_id, seconds
    from path
   order by depth desc
$$;
