-- GET /places/<slug>  One place, with its reviews, in a panel over the map with its
-- building picked out.

create or replace function api.place(slug text) returns api."text/html"
language plpgsql stable as $$
declare
  p      record;
  walk_s int;
  facts  text;
begin
  select b.*, c.name as cat, bl.name as bname, bl.slug as bslug, bl.skyway_level
    into p
    from data.live_businesses b
    join data.categories c on c.id = b.category_id
    join data.buildings bl on bl.id = b.building_id
   where b.slug = place.slug;
  if not found then
    return internal.not_found('place');
  end if;

  select w.seconds into walk_s from internal.walk_times(internal.my_home()) w where w.building_id = p.building_id;

  facts := concat_ws('',
    case when p.hours_note is not null then format('<tr><th>Hours</th><td>%s</td></tr>', internal.h(p.hours_note)) end,
    case when p.phone is not null then format('<tr><th>Phone</th><td><a href="tel:%s">%s</a></td></tr>',
                                              internal.h(regexp_replace(p.phone, '[^0-9+]', '', 'g')), internal.h(p.phone)) end,
    case when internal.safe_url(p.website) is not null then format('<tr><th>Website</th><td><a href="%s" rel="noopener">%s</a></td></tr>',
                                              internal.h(p.website), internal.h(regexp_replace(p.website, '^https?://(www\.)?', ''))) end);

  return internal.page(p.name, format($html$
%1$s
<article class="mb-8">
  <header class="mb-4">
    <h1>%2$s</h1>
    <p class="text-light">%3$s%4$s · %5$s in <a href="/buildings/%6$s">%7$s</a></p>
    <p>%8$s</p>
  </header>
  %9$s
  %10$s
  <p class="hstack"><a class="button" href="%11$s">Find route</a> %12$s%13$s</p>
</article>
<section id="reviews">%14$s</section>
$html$,
    internal.panel_close(),
    internal.h(p.name),
    internal.h(p.cat),
    case when p.price is not null then ' · ' || internal.price_tag(p.price) else '' end,
    case when p.level = p.skyway_level then 'Skyway level' else 'Level ' || p.level end
      || coalesce(', suite ' || internal.h(p.suite), ''),
    p.bslug, internal.h(p.bname),
    internal.stars((select round(avg(r.rating), 1) from data.live_reviews r where r.business_id = p.id),
                   (select count(*)::int from data.live_reviews r where r.business_id = p.id)),
    coalesce('<p>' || internal.h(p.description) || '</p>', ''),
    case when facts <> '' then '<table class="mb-4"><tbody>' || facts || '</tbody></table>' else '' end,
    internal.route_href(p.bslug), internal.walk_badge(walk_s),
    case when internal.is_admin()
         then format(' <a class="button outline" href="/admin/places/%s">Edit</a>', p.slug) else '' end,
    internal.reviews_section(p.id)),
    main_class => 'panel', map => internal.map_svg('{}', p.building_id));
end $$;
