-- The skyway map, drawn as SVG from building coordinates. It zooms in the browser
-- (static/app.js), and its markers and names keep their size on screen as it does:
-- each is drawn in pixels round its spot, in a group that static/site.css scales to
-- fit the zoom. The browser also decides which names fit at each zoom, so the
-- street names are placed there too.

-- How the map places a latitude and longitude: north up, the buildings filling a
-- 600 × 420 area inside a margin, so x = 60 + (lon - lon0) * kx and
-- y = 30 + (lat1 - lat) * ky. w and h are the drawing's size (the SVG's viewBox).
create or replace function internal.map_frame(
    out lon0 float8,
    out lat1 float8,
    out kx float8,
    out ky float8,
    out w numeric,
    out h numeric
)
language sql stable as $$
    select
        e.lon0,
        e.lat1,
        e.k * 111320 * sc.s,
        110540 * sc.s,
        round((120 + d.w_m * sc.s)::numeric),
        round((70 + d.h_m * sc.s)::numeric)
    from (
        select min(lat) as lat0, max(lat) as lat1, min(lon) as lon0, max(lon) as lon1, cos(radians(avg(lat))) as k
        from data.buildings
    ) e,
        lateral (
            select
                greatest((e.lon1 - e.lon0) * e.k * 111320, 1) as w_m,
                greatest((e.lat1 - e.lat0) * 110540, 1) as h_m
        ) d,
        lateral (select least(600 / d.w_m, 420 / d.h_m) as s) sc
$$;

-- A five-pointed star centred on (x, y), its first point straight up: your building.
create or replace function internal.star(x numeric, y numeric) returns text
language sql stable as $$
    select internal.tpl(
        template => '<polygon points="{{points}}"/>',
        vals => jsonb_build_object(
            'points', string_agg(
                round((x + r * cos(a))::numeric, 1) || ',' || round((y + r * sin(a))::numeric, 1),
                ' '
                order by i
            )
        )
    )
    from generate_series(0, 9) i,
        lateral (select radians(-90 + 36 * i) as a, case when i % 2 = 0 then 11 else 4.6 end as r) p
$$;

-- The streets under the skyways (<g class="streets">): a group for each street,
-- named in data-name, holding its rows as lines. Streets run on past the drawing,
-- to fill the window around it. Their names are placed by static/app.js.
create or replace function internal.map_streets() returns text
language sql stable as $$
    with f as (
        select * from internal.map_frame()
    ),

    st as (
        select
            s.name,
            string_agg(
                internal.tpl(
                    template => '<line x1="{{x1}}" y1="{{y1}}" x2="{{x2}}" y2="{{y2}}"/>',
                    vals => jsonb_build_object(
                        'x1', round((60 + (s.a_lon - f.lon0) * f.kx)::numeric, 1),
                        'y1', round((30 + (f.lat1 - s.a_lat) * f.ky)::numeric, 1),
                        'x2', round((60 + (s.b_lon - f.lon0) * f.kx)::numeric, 1),
                        'y2', round((30 + (f.lat1 - s.b_lat) * f.ky)::numeric, 1)
                    )
                ),
                ''
                order by s.id
            ) as lines
        from data.streets s, f
        group by s.name
    )

    select coalesce(
        '<g class="streets">'
            || string_agg(
                internal.tpl(
                    template => '<g data-name="{{name}}">{{{lines}}}</g>',
                    vals => jsonb_build_object('name', name, 'lines', lines)
                ),
                ''
                order by name
            )
            || '</g>',
        ''
    )
    from st
$$;

-- SVG map of the whole skyway, north up, over the streets. `route` (a path's
-- ordered node ids, junctions included) is highlighted, `focus` gets a ring, and
-- the viewer's own building is a star. Each skyway is a line between its ends, so
-- where a tunnel forks at a junction its lines meet there; a junction has no marker.
-- A skyway that's closed is dotted.
-- Each building is a group at its spot (.bldg) holding its marker and name in
-- pixels (.mk). The most important come last, so they're drawn on top and named
-- first when not every name fits: the building the page is about (or a route's
-- start), a route's end, its other stops, your building, then buildings with more
-- places, then more skyways. JIT is off: compiling never pays off for a drawing
-- this small, and tables too small for autovacuum to analyze (data.junctions, the
-- sample data) led the planner to compile for a quarter of a second.
create or replace function internal.map_svg(route bigint[] default '{}', focus bigint default null) returns text
language sql stable set jit = off as $$
    with fr as (
        select * from internal.map_frame()
    ),

    spot as (
        select
            s.id,
            round((60 + (s.lon - fr.lon0) * fr.kx)::numeric, 1) as x,
            round((30 + (fr.lat1 - s.lat) * fr.ky)::numeric, 1) as y
        from data.skyway_spots s, fr
    ),

    pt as (
        select
            b.id,
            b.slug,
            b.name,
            coalesce(b.short_name, b.name) as label,
            spot.x,
            spot.y,
            b.id = any(route) as on_route,
            b.id = focus as is_focus,
            b.id = internal.my_home() as is_home,
            case
                when b.id = focus then 4
                when b.id = route[array_upper(route, 1)] then 3
                when b.id = any(route) then 2
                when b.id = internal.my_home() then 1
                else 0
            end as rank,
            (select count(*) from data.live_businesses lb where lb.building_id = b.id) as places,
            (select count(*) from data.skyway_links l where b.id in (l.a_id, l.b_id)) as links
        from data.buildings b
            join spot on spot.id = b.id
    ),

    hops as (
        select route[i] as f, route[i + 1] as t
        from generate_subscripts(route, 1) i
        where i < array_upper(route, 1)
    ),

    lines as (
        select coalesce(
            string_agg(
                internal.tpl(
                    template => '<line x1="{{x1}}" y1="{{y1}}" x2="{{x2}}" y2="{{y2}}" class="{{class}}"/>',
                    vals => jsonb_build_object(
                        'x1', pa.x,
                        'y1', pa.y,
                        'x2', pb.x,
                        'y2', pb.y,
                        'class', concat_ws(
                            ' ',
                            'sky',
                            case when exists (
                                select 1
                                from hops
                                where (hops.f = l.a_id and hops.t = l.b_id)
                                    or (hops.f = l.b_id and hops.t = l.a_id)
                            )
                                then 'on'
                            end,
                            case when internal.link_closed(l.closed_until, now()) then 'closed' end
                        )
                    )
                ),
                ''
                order by l.id
            ),
            ''
        ) as svg
        from data.skyway_links l
            join spot pa on pa.id = l.a_id
            join spot pb on pb.id = l.b_id
    ),

    nodes as (
        select coalesce(
            string_agg(
                internal.tpl(
                    template => '<a href="/buildings/{{slug}}" aria-label="{{name}}"><g class="{{class}}" transform="translate({{x}} {{y}})"><g class="mk">{{{marker}}}<text y="20">{{label}}</text></g></g></a>',
                    vals => jsonb_build_object(
                        'slug', slug,
                        'name', name || case when is_home then ' (your building)' else '' end,
                        'class', concat_ws(
                            ' ',
                            'bldg',
                            case when is_home then 'home' end,
                            case when on_route then 'on' end,
                            case when is_focus then 'focus' end
                        ),
                        'x', x,
                        'y', y,
                        'marker', case when is_home then internal.star(0, 0) else '<circle r="7"/>' end,
                        'label', label
                    )
                ),
                ''
                order by rank, places, links, id desc
            ),
            ''
        ) as svg
        from pt
    )

    select internal.tpl(
        template => '<svg class="map" viewBox="0 0 {{w}} {{h}}" role="img" aria-label="Skyway map">{{{streets}}}{{{lines}}}{{{nodes}}}</svg>',
        vals => jsonb_build_object(
            'w', fr.w,
            'h', fr.h,
            'streets', internal.map_streets(),
            'lines', lines.svg,
            'nodes', nodes.svg
        )
    )
    from fr, lines, nodes
$$;
