-- GET /buildings/<slug>  Hours, connections and places for one building.

create or replace function api.building(slug text) returns api."text/html"
language plpgsql stable as $$
declare
  bl     data.buildings;
  links  text;
  places text;
begin
  select * into bl from data.buildings b where b.slug = building.slug;
  if not found then
    return internal.not_found('building');
  end if;

  select string_agg(format('<li><a href="/buildings/%s">%s</a><span class="muted">%s</span><span class="end"><span class="walk">%s</span>%s%s</span></li>',
           o.slug, internal.h(o.name), internal.h(coalesce(l.crossing, 'Skyway')),
           internal.fmt_walk(w.walk_seconds),
           case when not w.step_free then '<span class="badge warn">Stairs</span>' else '' end,
           case when not l.verified then '<span class="badge" title="Sketched from a map, not walked yet">Unverified</span>' else '' end),
         '' order by o.name)
    into links
    from data.walk_edges w
    join data.skyway_links l on l.id = w.link_id
    join data.buildings o on o.id = w.to_id
   where w.from_id = bl.id;

  select string_agg(internal.place_card(b.slug, b.name, c.name, bl.name, b.price, r.avg_rating, r.reviews, null),
                    '' order by c.kind, b.name)
    into places
    from data.live_businesses b
    join data.categories c on c.id = b.category_id
    left join data.business_ratings r on r.business_id = b.id
   where b.building_id = bl.id;

  return internal.page(bl.name, format($html$
<nav class="crumbs"><a href="/buildings">Buildings</a></nav>
<section class="page-head">
  <h1>%s</h1>
  <p class="meta">%s%sSkyway on level %s</p>
  %s
</section>
<div class="grid two">
  <section class="card">
    <h2>Skyway hours %s</h2>
    %s
  </section>
  <section class="card">
    <h2>Connects to</h2>
    %s
    <p class="actions"><a class="button small" href="/route?start=%s">Route from here</a>
       <a class="button small ghost" href="/route?dest=%s">Route to here</a></p>
  </section>
</div>
<section>
  <h2>Places in %s</h2>
  %s
</section>
<div class="mapwrap">%s</div>$html$,
    internal.h(bl.name),
    internal.h(coalesce(bl.address, '')), case when bl.address is not null then ' · ' else '' end,
    bl.skyway_level,
    coalesce('<p class="description">' || internal.h(bl.description) || '</p>', ''),
    case when internal.is_open(bl.id, now()) then '<span class="badge open">Open now</span>'
         else '<span class="badge closed">Closed now</span>' end,
    internal.hours_table(bl.id),
    coalesce('<ul class="rows">' || links || '</ul>', '<p class="muted">No skyway connections recorded.</p>'),
    bl.slug, bl.slug,
    internal.h(bl.name),
    coalesce('<ul class="places">' || places || '</ul>', '<p class="empty">No places listed here yet.</p>'),
    coalesce(internal.map_svg('{}', bl.id), '')), 'buildings');
end $$;
