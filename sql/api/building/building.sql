-- GET /buildings/<slug>  A building's hours, connections and places, in a panel over
-- the map with the building picked out.

create or replace function api.building(slug text) returns api."text/html"
language plpgsql stable as $$
declare
  bl     data.buildings;
  walk_s int;
  links  text;
  places text;
begin
  select * into bl from data.buildings b where b.slug = building.slug;
  if not found then
    return internal.not_found('building');
  end if;

  select w.seconds into walk_s from internal.walk_times(internal.my_home()) w where w.building_id = bl.id;

  select string_agg(format('<li class="hstack justify-between"><span class="vstack gap-1"><a href="/buildings/%s"><strong>%s</strong></a>'
                           '<small class="text-light">%s</small></span><span class="hstack gap-2">'
                           '<span class="badge" data-variant="secondary">%s</span>%s%s</span></li>',
           o.slug, internal.h(o.name), internal.h(coalesce(l.crossing, 'Skyway')),
           internal.fmt_walk(w.walk_seconds),
           case when not w.step_free then '<span class="badge" data-variant="warning">Stairs</span>' else '' end,
           case when not l.verified then '<span class="badge outline" title="Sketched from a map, not walked yet">Unverified</span>' else '' end),
         '' order by o.name)
    into links
    from data.walk_edges w
    join data.skyway_links l on l.id = w.link_id
    join data.buildings o on o.id = w.to_id
   where w.from_id = bl.id;

  select string_agg(internal.place_card(b.slug, b.name, c.name, bl.name, b.price, r.avg_rating, r.reviews,
                                        null, mine.rating),
                    '' order by c.kind, b.name)
    into places
    from data.live_businesses b
    join data.categories c on c.id = b.category_id
    left join data.business_ratings r on r.business_id = b.id
    left join data.live_reviews mine on mine.business_id = b.id and mine.user_id = internal.uid()
   where b.building_id = bl.id;

  return internal.page(bl.name, format($html$
%s
<header class="mb-6">
  <h1>%s</h1>
  <p class="text-light">%sSkyway on level %s</p>
  %s
  <p class="hstack"><a class="button" href="%s">Find route</a> %s</p>
</header>
<section class="mb-6">
    <h2>Skyway hours %s</h2>
    %s
  </section>
<section class="mb-6">
    <h2>Connects to</h2>
    %s
</section>
<section>
  <h2>Places in %s</h2>
  %s
</section>
$html$,
    internal.panel_close(),
    internal.h(bl.name),
    coalesce(internal.h(bl.address) || ' · ', ''), bl.skyway_level,
    coalesce('<p>' || internal.h(bl.description) || '</p>', ''),
    internal.route_href(bl.slug), internal.walk_badge(walk_s),
    case when internal.is_open(bl.id, now()) then '<span class="badge" data-variant="success">Open now</span>'
         else '<span class="badge" data-variant="danger">Closed now</span>' end,
    internal.hours_table(bl.id),
    coalesce('<ul class="unstyled rows">' || links || '</ul>', '<p class="text-light">No skyway connections recorded.</p>'),
    internal.h(bl.name),
    coalesce('<ul class="unstyled rows places">' || places || '</ul>', '<p class="text-light">No places listed here yet.</p>')),
    main_class => 'panel', map => internal.map_svg('{}', bl.id));
end $$;
