-- Place cards and search results.

create or replace function internal.place_card(
  slug text, name text, category text, building text,
  price smallint, avg_rating numeric, reviews int, walk_s int
) returns text
language sql immutable as $$
  select format(
    '<li class="place"><a class="place-name" href="/places/%s">%s</a>'
    '<span class="meta">%s%s · %s</span>'
    '<span class="place-foot">%s%s</span></li>',
    slug, internal.h(name),
    internal.h(category),
    case when price is not null then ' · ' || internal.price_tag(price) else '' end,
    internal.h(building),
    internal.stars(avg_rating, reviews),
    case when walk_s is not null
         then format('<span class="walk" title="Walk from your building">%s walk</span>', internal.fmt_walk(walk_s))
         else '' end)
$$;

create or replace function internal.sort_options(selected text) returns text
language sql stable as $$
  select string_agg(format('<option value="%s"%s>%s</option>', v,
                      case when v = coalesce(selected, '') then ' selected' else '' end, label), '' order by ord)
    from (values (1, '', 'Best match'), (2, 'rating', 'Highest rated'), (3, 'walk', 'Shortest walk'),
                 (4, 'name', 'Name')) o(ord, v, label)
   where v <> 'walk' or internal.my_home() is not null
$$;

create or replace function internal.place_results_html(q text, category text, sort text) returns text
language plpgsql stable as $$
declare
  home   bigint := internal.my_home();
  tq     tsquery := internal.prefix_query(q);
  raw    text := nullif(trim(coalesce(q, '')), '');
  items  text;
  n      int;
  hint   text := '';
begin
  with walk as (
    select w.building_id, w.seconds from internal.walk_times(home) w
  ), hits as (
    select b.slug, b.name, c.name as cat, bl.name as bname, b.price, r.avg_rating, r.reviews,
           walk.seconds,
           row_number() over (order by
             case when sort = 'walk' then walk.seconds end nulls last,
             case when sort = 'rating' then r.avg_rating end desc nulls last,
             case when sort = 'name' then b.name end,
             case when tq is not null then ts_rank(b.search, tq) end desc nulls last,
             r.avg_rating desc nulls last, b.name) as ord
      from data.live_businesses b
      join data.categories c on c.id = b.category_id
      join data.buildings bl on bl.id = b.building_id
      left join data.business_ratings r on r.business_id = b.id
      left join walk on walk.building_id = b.building_id
     where (raw is null
            or b.search @@ tq
            or bl.name ilike internal.like_pattern(raw)
            or c.name ilike internal.like_pattern(raw))
       and (coalesce(category, '') = '' or c.slug = category)
  )
  select count(*)::int,
         string_agg(internal.place_card(h.slug, h.name, h.cat, h.bname, h.price, h.avg_rating,
                                        h.reviews, h.seconds), '' order by h.ord)
           filter (where h.ord <= 60)
    into n, items
    from hits h;

  if internal.uid() is null then
    hint := '<p class="hint"><a href="/login?next=/places">Sign in</a> and set your building to see walking times.</p>';
  elsif home is null then
    hint := '<p class="hint"><a href="/account">Set your building</a> to see walking times.</p>';
  end if;

  if n = 0 then
    return format('<p class="empty">Nothing matches &ldquo;%s&rdquo;. Try a cuisine, a kind of store or a building name.</p>',
                  internal.h(raw));
  end if;
  return format('<p class="count">%s %s</p>%s<ul class="places">%s</ul>',
                n, case when n = 1 then 'place' else 'places' end, hint, items);
end $$;
