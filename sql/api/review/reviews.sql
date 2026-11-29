-- GET /reviews  The places you've reviewed, newest first.

create or replace function api.reviews() returns api."text/html"
language plpgsql stable as $$
declare
  n     int;
  items text;
begin
  if internal.uid() is null then
    return internal.page('My reviews', internal.login_prompt('see your reviews', '/reviews'));
  end if;

  select count(*)::int,
         string_agg(format(
           '<li><div class="hstack justify-between"><span class="vstack gap-1"><a href="/places/%s"><strong>%s</strong></a>'
           '<small class="text-light">%s%s · %s</small></span><span class="hstack gap-2">%s '
           '<small class="text-light"><time datetime="%s">%s</time></small></span></div>%s</li>',
           b.slug, internal.h(b.name), internal.h(c.name),
           case when b.price is not null then ' · ' || internal.price_tag(b.price) else '' end, internal.h(bl.name),
           internal.stars(r.rating),
           to_char(r.updated_at, 'YYYY-MM-DD'), to_char(r.updated_at at time zone 'America/Chicago', 'Mon FMDD, YYYY'),
           coalesce('<p class="mt-2">' || internal.h(r.body) || '</p>', '')),
           '' order by r.updated_at desc)
    into n, items
    from data.live_reviews r
    join data.live_businesses b on b.id = r.business_id
    join data.categories c on c.id = b.category_id
    join data.buildings bl on bl.id = b.building_id
   where r.user_id = internal.uid();

  return internal.page('My reviews', format($html$
<header class="mb-6">
  <h1>My reviews</h1>
  <p class="text-light">%s</p>
</header>
%s$html$,
    case when n = 0 then 'You haven''t reviewed any places yet. Open a place to rate it.'
         else format('You''ve reviewed %s %s. To change or delete a review, open the place.',
                     n, case when n = 1 then 'place' else 'places' end) end,
    coalesce('<ul class="unstyled rows">' || items || '</ul>', '')));
end $$;
