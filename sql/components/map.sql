-- The skyway map, drawn as SVG from building coordinates.

-- How the map places a latitude and longitude: north up, the buildings filling a
-- 600 × 420 area inside a margin, so x = 60 + (lon - lon0) * kx and
-- y = 30 + (lat1 - lat) * ky. w and h are the drawing's size (the SVG's viewBox).
create or replace function internal.map_frame(out lon0 float8, out lat1 float8, out kx float8, out ky float8,
                                              out w numeric, out h numeric)
language sql stable as $$
  select e.lon0, e.lat1, e.k * 111320 * sc.s, 110540 * sc.s,
         round((120 + d.w_m * sc.s)::numeric), round((70 + d.h_m * sc.s)::numeric)
    from (select min(lat) as lat0, max(lat) as lat1, min(lon) as lon0, max(lon) as lon1,
                 cos(radians(avg(lat))) as k
            from data.buildings) e,
         lateral (select greatest((e.lon1 - e.lon0) * e.k * 111320, 1) as w_m,
                         greatest((e.lat1 - e.lat0) * 110540, 1) as h_m) d,
         lateral (select least(600 / d.w_m, 420 / d.h_m) as s) sc
$$;

-- A five-pointed star centred on (x, y), its first point straight up: your building.
create or replace function internal.star(x numeric, y numeric) returns text
language sql immutable as $$
  select format('<polygon points="%s"/>', string_agg(
           format('%s,%s', round((x + r * cos(a))::numeric, 1), round((y + r * sin(a))::numeric, 1)), ' ' order by i))
    from generate_series(0, 9) i,
         lateral (select radians(-90 + 36 * i) as a, case when i % 2 = 0 then 11 else 4.6 end as r) p
$$;

-- The streets under the skyways (<g class="streets">): every street, then their
-- names. Streets run on past the drawing, to fill the window around it. A name
-- goes along its street, wholly inside the drawing, and clear of the skyways, the
-- other streets, the building markers and the building names. Each street gets at
-- most one name per 150px stretch, as near the stretch's middle as fits and never
-- outside its middle half (so a street's names are at least 75px apart); a name
-- that doesn't fit is left out. "Clear" is measured from the line through the
-- middle of the name: 5.5px from a skyway's centre line, 7px from another street's,
-- 15px from a marker's centre and 10px from the line through a building name. Text
-- can't be measured here, so a name is taken to be 4.68px (0.52 × 9px) a character
-- and a building name 6.4px. The same for everyone: nothing depends on the viewer.
-- JIT is off: the planner expects far more spots to try than there are, and
-- compiling the query took seconds.
create or replace function internal.map_streets() returns text
language sql stable set jit = off as $$
  with f as (
    select * from internal.map_frame()
  ), st as (
    select s.id, s.name,
           60 + (s.a_lon - f.lon0) * f.kx as x1, 30 + (f.lat1 - s.a_lat) * f.ky as y1,
           60 + (s.b_lon - f.lon0) * f.kx as x2, 30 + (f.lat1 - s.b_lat) * f.ky as y2
      from data.streets s, f
  ), b as (
    select bl.id, 60 + (bl.lon - f.lon0) * f.kx as x, 30 + (f.lat1 - bl.lat) * f.ky as y,
           length(coalesce(bl.short_name, bl.name)) as chars
      from data.buildings bl, f
  ), obstacles as materialized (  -- built once, not once per spot tried
    select o.*, box(o.seg[0], o.seg[1]) as bounds  -- for a quick first check
      from (
        select null::bigint as street, lseg(point(pa.x, pa.y), point(pb.x, pb.y)) as seg, 5.5 as clear
          from data.skyway_links l join b pa on pa.id = l.a_id join b pb on pb.id = l.b_id
        union all
        select st.id, lseg(point(st.x1, st.y1), point(st.x2, st.y2)), 7 from st
        union all
        select null, lseg(point(b.x, b.y), point(b.x, b.y)), 15 from b
        union all  -- a building name: centred under its marker, its middle 16px below it
        select null, lseg(point(b.x - 3.2 * b.chars, b.y + 16), point(b.x + 3.2 * b.chars, b.y + 16)), 10 from b
      ) o
  ), vis as materialized (
    -- Each street's direction, its name's half-length, and the part of it inside the
    -- drawing: from ta to tb, as fractions of the way from one end to the other.
    select st.*, f.w, f.h, d.len, d.ux, d.uy, 2.34 * length(st.name) as hw,
           greatest(0, least(c.tx0, c.tx1), least(c.ty0, c.ty1)) as ta,
           least(1, greatest(c.tx0, c.tx1), greatest(c.ty0, c.ty1)) as tb
      from st, f,
           lateral (select sqrt((st.x2 - st.x1) ^ 2 + (st.y2 - st.y1) ^ 2) as len) l,
           lateral (select l.len, (st.x2 - st.x1) / l.len as ux, (st.y2 - st.y1) / l.len as uy) d,
           lateral (select
             case when st.x2 <> st.x1 then -st.x1 / (st.x2 - st.x1) when st.x1 between 0 and f.w then -1e9 else 2 end as tx0,
             case when st.x2 <> st.x1 then (f.w - st.x1) / (st.x2 - st.x1) when st.x1 between 0 and f.w then 1e9 else 2 end as tx1,
             case when st.y2 <> st.y1 then -st.y1 / (st.y2 - st.y1) when st.y1 between 0 and f.h then -1e9 else 2 end as ty0,
             case when st.y2 <> st.y1 then (f.h - st.y1) / (st.y2 - st.y1) when st.y1 between 0 and f.h then 1e9 else 2 end as ty1) c
     where l.len > 0
  ), stretch as materialized (
    -- 150px stretches from the street's first end; only those whose middle half
    -- is at least partly inside the drawing
    select v.*, i, 150 as sl
      from vis v,
           lateral (select ceil(v.len / 150)::int as n) n,
           generate_series(0, n.n - 1) i
     where v.tb > v.ta and (i + 0.75) * 150 >= v.ta * v.len and (i + 0.25) * 150 <= v.tb * v.len
  ), names as (
    -- Try the stretch's middle, then 2px either side, 4px, and so on to a quarter of
    -- the stretch, and take the first spot that's clear.
    select s.id, s.i, s.name, p.cx, p.cy, s.ux, s.uy
      from stretch s
      cross join lateral (
        select c.cx, c.cy
          from generate_series(0, 2 * floor(s.sl / 8)::int) j,
               lateral (select (s.i + 0.5) * s.sl + case when j % 2 = 1 then j + 1 else -j end as d) o,
               lateral (select s.x1 + o.d * s.ux as cx, s.y1 + o.d * s.uy as cy) c,
               lateral (select lseg(point(c.cx - s.ux * s.hw, c.cy - s.uy * s.hw),
                                    point(c.cx + s.ux * s.hw, c.cy + s.uy * s.hw)) as seg,
                               -- the name's box, grown by the most any obstacle needs (15px)
                               box(point(c.cx - abs(s.ux) * s.hw - 15, c.cy - abs(s.uy) * s.hw - 15),
                                   point(c.cx + abs(s.ux) * s.hw + 15, c.cy + abs(s.uy) * s.hw + 15)) as near) n
         where c.cx - abs(s.ux) * s.hw >= 0 and c.cx + abs(s.ux) * s.hw <= s.w
           and c.cy - abs(s.uy) * s.hw >= 0 and c.cy + abs(s.uy) * s.hw <= s.h
           and not exists (select 1 from obstacles ob
                            where ob.bounds && n.near and ob.street is distinct from s.id
                              and (ob.seg <-> n.seg) < ob.clear)
         limit 1) p
  )
  select case when exists (select 1 from st) then
    '<g class="streets">'
    || (select string_agg(format('<line x1="%s" y1="%s" x2="%s" y2="%s"/>',
                                 round(x1::numeric, 1), round(y1::numeric, 1), round(x2::numeric, 1), round(y2::numeric, 1)),
                          '' order by id) from st)
    || coalesce((select string_agg(format('<text x="%1$s" y="%2$s" dy=".35em" transform="rotate(%3$s %1$s %2$s)">%4$s</text>',
                                          round(cx::numeric, 1), round(cy::numeric, 1), round(a::numeric, 1), internal.h(name)),
                                   '' order by id, i)
                   from names,
                        -- the angle of the street, turned so the name reads left to right
                        lateral (select case when deg > 90 then deg - 180 when deg <= -90 then deg + 180 else deg end as a
                                   from (select degrees(atan2(uy, ux)) as deg) g) r), '')
    || '</g>'
  else '' end
$$;

-- SVG map of the whole skyway, north up, over the streets. `route` (ordered
-- building ids) is highlighted, `focus` gets a ring, and the viewer's own building
-- is a star.
create or replace function internal.map_svg(route bigint[] default '{}', focus bigint default null) returns text
language sql stable as $$
  with fr as (
    select * from internal.map_frame()
  ), pt as (
    select b.id, b.slug, b.name, coalesce(b.short_name, b.name) as label,
           round((60 + (b.lon - fr.lon0) * fr.kx)::numeric, 1) as x,
           round((30 + (fr.lat1 - b.lat) * fr.ky)::numeric, 1) as y,
           b.id = any(route) as on_route,
           b.id = focus as is_focus,
           b.id = internal.my_home() as is_home
      from data.buildings b, fr
  ), hops as (
    select route[i] as f, route[i + 1] as t
      from generate_subscripts(route, 1) i
     where i < array_upper(route, 1)
  ), lines as (
    select coalesce(string_agg(format('<line x1="%s" y1="%s" x2="%s" y2="%s" class="%s"><title>%s</title></line>',
             pa.x, pa.y, pb.x, pb.y,
             concat_ws(' ', 'sky',
               case when exists (select 1 from hops
                                  where (hops.f = l.a_id and hops.t = l.b_id)
                                     or (hops.f = l.b_id and hops.t = l.a_id)) then 'on' end),
             internal.h(coalesce(l.crossing, 'Skyway'))), ''), '') as svg
      from data.skyway_links l
      join pt pa on pa.id = l.a_id
      join pt pb on pb.id = l.b_id
  ), nodes as (
    select coalesce(string_agg(format(
             '<a href="/buildings/%s"><g class="%s">%s<text x="%s" y="%s">%s</text><title>%s%s</title></g></a>',
             slug,
             concat_ws(' ', 'bldg', case when is_home then 'home' end, case when on_route then 'on' end,
                       case when is_focus then 'focus' end),
             case when is_home then internal.star(x, y) else format('<circle cx="%s" cy="%s" r="7"/>', x, y) end,
             x, y + 20, internal.h(label), internal.h(name), case when is_home then ' (your building)' else '' end),
             '' order by on_route, id), '') as svg
      from pt
  )
  select format('<svg class="map" viewBox="0 0 %s %s" role="img" aria-label="Skyway map">%s%s%s</svg>',
                fr.w, fr.h, internal.map_streets(), lines.svg, nodes.svg)
    from fr, lines, nodes
$$;
