-- The skyway graph: walking times, opening hours, shortest paths.
-- Everything here is `stable` and read-only, so it also runs on read replicas.

create or replace function internal.distance_m(lat1 float8, lon1 float8, lat2 float8, lon2 float8) returns float8
language sql immutable as $$
    select sqrt(power((lon2 - lon1) * cos(radians((lat1 + lat2) / 2)) * 111320, 2) + power((lat2 - lat1) * 110540, 2))
$$;

-- Buildings and junctions are the skyway graph's nodes (data.skyway_nodes): a new
-- one gets its id there (unless it brings one, as a restore does), and removing one
-- removes its node, and so its links.
create or replace function internal.skyway_node() returns trigger
language plpgsql as $$
begin
    if tg_op = 'INSERT' then
        if new.id is null then
            insert into data.skyway_nodes default values returning id into new.id;
        end if;
        return new;
    end if;
    delete from data.skyway_nodes where id = old.id;
    return null;
end $$;

create or replace trigger buildings_node
    before insert on data.buildings
    for each row execute function internal.skyway_node();

create or replace trigger buildings_node_removed
    after delete on data.buildings
    for each row execute function internal.skyway_node();

create or replace trigger junctions_node
    before insert on data.junctions
    for each row execute function internal.skyway_node();

create or replace trigger junctions_node_removed
    after delete on data.junctions
    for each row execute function internal.skyway_node();

-- Links are stored once, low id first. A link with no walk time gets one from its
-- ends' coordinates: 1.2 m/s centre to centre, plus 15 s at each building end for
-- doors and corners. So a link between two buildings gets 30 s, and a walk through
-- junctions gets no more than that; two junctions on one spot are still 1 s apart.
-- (This reads the tables, not data.skyway_spots: views are dropped while migrations
-- run.)
create or replace function internal.link_fill() returns trigger
language plpgsql as $$
declare
    t bigint;
begin
    if new.a_id > new.b_id then
        t := new.a_id; new.a_id := new.b_id; new.b_id := t;
    end if;
    if new.walk_seconds is null then
        select greatest(round(internal.distance_m(a.lat, a.lon, b.lat, b.lon) / 1.2 + 15 * (a.doors + b.doors)), 1)::int
        into new.walk_seconds
        from (
            select lat, lon, 1 as doors from data.buildings where id = new.a_id
            union all
            select lat, lon, 0 from data.junctions where id = new.a_id
        ) a, (
            select lat, lon, 1 as doors from data.buildings where id = new.b_id
            union all
            select lat, lon, 0 from data.junctions where id = new.b_id
        ) b;
    end if;
    return new;
end $$;

create or replace trigger skyway_links_fill
    before insert or update on data.skyway_links
    for each row execute function internal.link_fill();

-- Is the building's skyway level open at this moment? (null time = ignore hours)
-- A junction has no hours, so it's always open.
create or replace function internal.is_open(b bigint, at_time timestamptz) returns boolean
language sql stable as $$
    select at_time is null
        or not exists (select 1 from data.building_hours bh where bh.building_id = b)
        or exists (
            select 1
            from data.building_hours bh
            where bh.building_id = b
                and bh.dow = extract(dow from at_time at time zone 'America/Chicago')
                and (at_time at time zone 'America/Chicago')::time >= bh.opens
                and (at_time at time zone 'America/Chicago')::time < bh.closes
        )
$$;

-- Is a skyway closed on this day? closed_until is the day it reopens.
create or replace function internal.link_closed(closed_until date, at_time timestamptz) returns boolean
language sql stable as $$
    select coalesce(closed_until > (at_time at time zone 'America/Chicago')::date, false)
$$;

-- A closed skyway's badge: until when, if anyone knows.
create or replace function internal.closed_label(closed_until date) returns text
language sql stable as $$
    select case when closed_until = 'infinity'
        then 'Closed'
        else 'Closed until ' || to_char(closed_until, 'Mon FMDD')
    end
$$;

-- Dijkstra from one building to every reachable node: buildings and junctions,
-- which callers tell apart by joining the one they want. The graph is small (a few
-- hundred nodes at most), so plain arrays indexed by node id are fast enough and
-- need no temp tables, which read-only transactions and replicas don't allow.
-- Skyways closed then (or now, with no time) are never used.
create or replace function internal.walk_times(
    start_id bigint,
    at_time timestamptz default null   -- skip buildings closed at this time
)
returns table (node_id bigint, seconds int, prev_id bigint, link_id bigint)
language plpgsql stable as $$
declare
    dist  int[] := '{}'::int[];
    prev  bigint[] := '{}'::bigint[];
    via   bigint[] := '{}'::bigint[];
    seen  boolean[] := '{}'::boolean[];
    u     int;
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
                and not internal.link_closed(w.closed_until, coalesce(at_time, now()))
                and internal.is_open(w.to_id, at_time)
        loop
            if dist[e.v] is null or dist[u] + e.s < dist[e.v] then
                dist[e.v] := dist[u] + e.s;
                prev[e.v] := u;
                via[e.v] := e.l;
            end if;
        end loop;
    end loop;

    for i in array_lower(dist, 1) .. array_upper(dist, 1) loop
        if dist[i] is not null then
            node_id := i; seconds := dist[i]; prev_id := prev[i]; link_id := via[i];
            return next;
        end if;
    end loop;
end $$;

-- The buildings a building connects to: one skyway or tunnel away, through any
-- junctions but never through another building. Each comes once, with its shortest
-- walk (the first by crossings when two tie), the crossings on the way, in order
-- and each named once (null when none has a name), and its links. A walk with a
-- closed skyway on it is still listed, with the day the last of them reopens.
create or replace function internal.neighbours(b bigint)
returns table (building_id bigint, crossings text, walk_seconds int, link_ids bigint[], closed_until date)
language sql stable as $$
    with recursive walk as (
        select
            e.to_id as node_id,
            e.walk_seconds as seconds,
            array[b, e.to_id] as visited,
            array_remove(array[e.crossing], null) as crossings,
            array[e.link_id] as link_ids
        from data.walk_edges e
        where e.from_id = b
        union all
        select
            e.to_id,
            w.seconds + e.walk_seconds,
            w.visited || e.to_id,
            case when e.crossing is null or e.crossing = w.crossings[cardinality(w.crossings)]
                then w.crossings
                else w.crossings || e.crossing
            end,
            w.link_ids || e.link_id
        from walk w
            join data.junctions j on j.id = w.node_id
            join data.walk_edges e on e.from_id = w.node_id
        where e.to_id <> all (w.visited)
    )

    select distinct on (w.node_id)
        w.node_id,
        nullif(array_to_string(w.crossings, ', then '), ''),
        w.seconds,
        w.link_ids,
        (
            select max(l.closed_until)
            from data.skyway_links l
            where l.id = any (w.link_ids) and internal.link_closed(l.closed_until, now())
        )
    from walk w
        join data.buildings bl on bl.id = w.node_id
    order by w.node_id, w.seconds, w.crossings
$$;

-- The shortest path as ordered steps: step 1 is the start (no link), each later
-- step is the node reached (a building or a junction) and the link used to get there.
create or replace function internal.walk_path(
    from_id bigint,
    to_id bigint,
    at_time timestamptz default null
)
returns table (step int, node_id bigint, link_id bigint, seconds int)
language sql stable as $$
    with recursive t as (
        select * from internal.walk_times(from_id, at_time)
    ),

    path as (
        select t.node_id, t.prev_id, t.link_id, t.seconds, 0 as depth
        from t
        where t.node_id = to_id
        union all
        select t.node_id, t.prev_id, t.link_id, t.seconds, path.depth + 1
        from t
            join path on t.node_id = path.prev_id
    )

    select (row_number() over (order by depth desc))::int, node_id, link_id, seconds
    from path
    order by depth desc
$$;
