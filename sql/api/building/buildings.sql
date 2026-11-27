-- GET /buildings  Every building, with the skyway map.

create or replace function api.buildings() returns api."text/html"
language plpgsql stable as $$
declare
  home  bigint := internal.my_home();
  items text;
  n     int;
begin
  with walk as (
    select w.building_id, w.seconds from internal.walk_times(home) w
  )
  select count(*)::int, string_agg(format(
           '<li><a href="/buildings/%s">%s</a><span class="muted">%s</span><span>%s %s</span><span class="end">%s%s</span></li>',
           bl.slug, internal.h(bl.name), internal.h(coalesce(bl.address, '')),
           (select count(*) from data.live_businesses b where b.building_id = bl.id),
           case when (select count(*) from data.live_businesses b where b.building_id = bl.id) = 1 then 'place' else 'places' end,
           case when bl.id = home then '<span class="badge">Your building</span>'
                when walk.seconds is not null then format('<span class="walk">%s walk</span>', internal.fmt_walk(walk.seconds))
                else '' end,
           case when not internal.is_open(bl.id, now()) then '<span class="badge closed">Closed now</span>' else '' end),
         '' order by bl.name)
    into n, items
    from data.buildings bl
    left join walk on walk.building_id = bl.id;

  return internal.page('Buildings', format($html$
<section class="page-head">
  <h1>Buildings</h1>
  <p class="lead">%s buildings connected by %s skyways. Select a building to see its hours, connections and places.</p>
</section>
<div class="mapwrap">%s</div>
<ul class="rows">%s</ul>$html$,
    n, (select count(*) from data.skyway_links), coalesce(internal.map_svg(), ''), coalesce(items, '')), 'buildings');
end $$;
