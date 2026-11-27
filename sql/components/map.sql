-- The skyway map, drawn as SVG from building coordinates.

-- SVG map of the whole skyway, north up. `route` (ordered building ids) is
-- highlighted, `focus` gets a ring.
create or replace function internal.map_svg(route bigint[] default '{}', focus bigint default null) returns text
language sql stable as $$
  with ext as (
    select min(lat) as lat0, max(lat) as lat1, min(lon) as lon0, max(lon) as lon1,
           cos(radians(avg(lat))) as k
      from data.buildings
  ), sc as (
    select ext.*, w_m, h_m, least(600 / w_m, 420 / h_m) as s
      from ext,
           lateral (select greatest((lon1 - lon0) * k * 111320, 1) as w_m,
                           greatest((lat1 - lat0) * 110540, 1) as h_m) d
  ), pt as (
    select b.id, b.slug, b.name, coalesce(b.short_name, b.name) as label,
           round((60 + (b.lon - sc.lon0) * sc.k * 111320 * sc.s)::numeric, 1) as x,
           round((30 + (sc.lat1 - b.lat) * 110540 * sc.s)::numeric, 1) as y,
           b.id = any(route) as on_route,
           b.id = focus as is_focus
      from data.buildings b, sc
  ), hops as (
    select route[i] as f, route[i + 1] as t
      from generate_subscripts(route, 1) i
     where i < array_upper(route, 1)
  ), lines as (
    select coalesce(string_agg(format('<line x1="%s" y1="%s" x2="%s" y2="%s" class="%s"><title>%s</title></line>',
             pa.x, pa.y, pb.x, pb.y,
             concat_ws(' ', 'sky',
               case when not l.step_free then 'stairs' end,
               case when exists (select 1 from hops
                                  where (hops.f = l.a_id and hops.t = l.b_id)
                                     or (hops.f = l.b_id and hops.t = l.a_id)) then 'on' end),
             internal.h(coalesce(l.crossing, 'Skyway'))), ''), '') as svg
      from data.skyway_links l
      join pt pa on pa.id = l.a_id
      join pt pb on pb.id = l.b_id
  ), nodes as (
    select coalesce(string_agg(format(
             '<a href="/buildings/%s"><g class="%s"><circle cx="%s" cy="%s" r="7"/><text x="%s" y="%s">%s</text><title>%s</title></g></a>',
             slug,
             concat_ws(' ', 'bldg', case when on_route then 'on' end, case when is_focus then 'focus' end),
             x, y, x, y + 20, internal.h(label), internal.h(name)), '' order by on_route, id), '') as svg
      from pt
  )
  select format('<svg class="map" viewBox="0 0 %s %s" role="img" aria-label="Skyway map">%s%s</svg>',
                round((120 + w_m * s)::numeric), round((70 + h_m * s)::numeric), lines.svg, nodes.svg)
    from sc, lines, nodes
$$;
