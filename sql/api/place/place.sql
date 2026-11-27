-- GET /places/<slug>  One place, with its reviews.

create or replace function api.place(slug text) returns api."text/html"
language plpgsql stable as $$
declare
  p      record;
  home   bigint := internal.my_home();
  walk_s int;
  home_slug text;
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

  if home is not null then
    select w.seconds into walk_s from internal.walk_times(home) w where w.building_id = p.building_id;
    select bl.slug into home_slug from data.buildings bl where bl.id = home;
  end if;

  facts := concat_ws('',
    case when p.hours_note is not null then format('<dt>Hours</dt><dd>%s</dd>', internal.h(p.hours_note)) end,
    case when p.phone is not null then format('<dt>Phone</dt><dd><a href="tel:%s">%s</a></dd>',
                                              internal.h(regexp_replace(p.phone, '[^0-9+]', '', 'g')), internal.h(p.phone)) end,
    case when internal.safe_url(p.website) is not null then format('<dt>Website</dt><dd><a href="%s" rel="noopener">%s</a></dd>',
                                              internal.h(p.website), internal.h(regexp_replace(p.website, '^https?://(www\.)?', ''))) end);

  return internal.page(p.name, format($html$
<nav class="crumbs"><a href="/places">Places</a> / <a href="/buildings/%1$s">%2$s</a></nav>
<article class="place-page">
  <header>
    <h1>%3$s</h1>
    <p class="meta">%4$s%5$s · %6$s in <a href="/buildings/%1$s">%2$s</a></p>
    <p>%7$s</p>
  </header>
  %8$s
  %9$s
  <p class="actions">%10$s%11$s</p>
</article>
<section id="reviews" class="reviews">%12$s</section>$html$,
    p.bslug, internal.h(p.bname),
    internal.h(p.name),
    internal.h(p.cat),
    case when p.price is not null then ' · ' || internal.price_tag(p.price) else '' end,
    case when p.level = p.skyway_level then 'Skyway level' else 'Level ' || p.level end
      || coalesce(', suite ' || internal.h(p.suite), ''),
    internal.stars((select round(avg(r.rating), 1) from data.live_reviews r where r.business_id = p.id),
                   (select count(*)::int from data.live_reviews r where r.business_id = p.id)),
    coalesce('<p class="description">' || internal.h(p.description) || '</p>', ''),
    case when facts <> '' then '<dl class="facts">' || facts || '</dl>' else '' end,
    case
      when home_slug is not null and walk_s is not null then
        format('<a class="button" href="/route?start=%s&amp;dest=%s">Walk here: %s from your building</a>',
               home_slug, p.bslug, internal.fmt_walk(walk_s))
      when home_slug is not null then
        '<span class="muted">No skyway route from your building.</span>'
      else format('<a class="button" href="/route?dest=%s">Find a route here</a>', p.bslug)
    end,
    case when internal.is_admin()
         then format(' <a class="button ghost" href="/admin/places/%s">Edit</a>', p.slug) else '' end,
    internal.reviews_section(p.id)), 'places');
end $$;
