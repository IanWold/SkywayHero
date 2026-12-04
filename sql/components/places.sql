-- Places and buildings in lists, and search results.

-- A link to the route page with this building as To. Signed in with a building
-- set, From is yours (the route page would pick it anyway; this way the link says
-- so, and design/design-snapshot can tell a finished route from an empty form).
-- A plain URL: a template's {{href}} escapes the &.
create or replace function internal.route_href(dest text) returns text
language sql stable as $$
    select '/route?'
        || coalesce('start=' || (select bl.slug from data.buildings bl where bl.id = internal.my_home()) || '&', '')
        || 'dest=' || dest
$$;

-- The walk from your building, as a badge.
create or replace function internal.walk_badge(walk_s int) returns text
language sql stable as $$
    select case when walk_s is not null
        then internal.badge(internal.fmt_walk(walk_s) || ' walk', 'secondary')
        else ''
    end
$$;

-- What a place is and where, under its name in lists: "Pho · $$ · IDS Center".
create or replace function internal.place_details(category text, price smallint, building text) returns text
language sql stable as $$
    select internal.tpl(
        template => '{{category}}{{price}} · {{building}}',
        vals => jsonb_build_object(
            'category', category,
            'price', case when price is not null then ' · ' || internal.price_tag(price) else '' end,
            'building', building
        )
    )
$$;

-- A place in a list (ul.unstyled.rows.places): its name and details, the walk from
-- your building, its rating and yours. With `route` (a building slug), a Find route
-- button too (the list is then .with-route).
create or replace function internal.place_card(
    slug text,
    name text,
    category text,
    building text,
    price smallint,
    avg_rating numeric,
    reviews int,
    walk_s int,
    my_rating smallint,
    route text default null
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li>
    <a href="/places/{{slug}}"><strong>{{name}}</strong></a>
    <small class="text-light">{{{details}}}</small>
    {{{walk}}}{{{stars}}}{{{my_stars}}}{{{route_button}}}
</li>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'details', internal.place_details(category, price, building),
            'walk', internal.walk_badge(walk_s),
            'stars', internal.stars(avg_rating, reviews),
            'my_stars', case when my_rating is not null then internal.my_stars(my_rating) else '' end,
            'route_button',
                case when route is not null
                    then internal.tpl(
                        template => '<a class="button small outline" href="{{href}}">Find route</a>',
                        vals => jsonb_build_object('href', internal.route_href(route))
                    )
                    else ''
                end
        )
    )
$$;

-- A building in search results (ul.places.with-route): its address and how many
-- places it has, the walk from your building, and a Find route button.
create or replace function internal.building_card(slug text, name text, address text, places int, walk_s int)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li>
    <a href="/buildings/{{slug}}"><strong>{{name}}</strong></a>
    <small class="text-light">{{address}}{{places}} {{places_word}}</small>
    {{{walk}}}<a class="button small outline" href="{{route_href}}">Find route</a>
</li>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'address', coalesce(address || ' · ', ''),
            'places', places,
            'places_word', internal.plural(places, 'place', 'places'),
            'walk', internal.walk_badge(walk_s),
            'route_href', internal.route_href(slug)
        )
    )
$$;

create or replace function internal.sort_options(selected text) returns text
language sql stable as $$
    select string_agg(internal.option(v, label, v = coalesce(selected, '')), '' order by ord)
    from (
        values (1, '', 'Best match'), (2, 'rating', 'Highest rated'), (3, 'walk', 'Shortest walk'), (4, 'name', 'Name')
    ) o(ord, v, label)
    where v <> 'walk' or internal.my_home() is not null
$$;

-- A section of search results: Buildings or Places, how many, and the list items.
create or replace function internal.results_section(heading text, n int, noun text, nouns text, items_html text)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<section>
    <h2>{{heading}} <small class="text-light">{{n}} {{noun}}</small></h2>
    <ul class="unstyled rows places with-route">{{{items}}}</ul>
</section>$html$,

        vals => jsonb_build_object(
            'heading', heading,
            'n', n,
            'noun', internal.plural(n, noun, nouns),
            'items', items_html
        )
    )
$$;

-- Search results: buildings (for a search by text, with no category chosen) and
-- places, each with a Find route button. `category` is one of the kinds
-- (internal.kinds) or a category's slug.
create or replace function internal.place_results_html(q text, category text, sort text) returns text
language plpgsql stable as $$
declare
    home   bigint := internal.my_home();
    me     bigint := internal.uid();
    tq     tsquery := internal.prefix_query(q);
    raw    text := nullif(trim(coalesce(q, '')), '');
    cat    text := nullif(category, '');
    items  text;
    n      int;
    bitems text;
    nb     int := 0;
    hint   text := '';
begin
    with walk as (
        select w.node_id as building_id, w.seconds from internal.walk_times(home) w
    ),

    hits as (
        select
            b.slug,
            b.name,
            c.name as cat,
            bl.name as bname,
            bl.slug as bslug,
            b.price,
            r.avg_rating,
            r.reviews,
            walk.seconds,
            mine.rating as my_rating,
            row_number() over (
                order by
                    case when sort = 'walk' then walk.seconds end nulls last,
                    case when sort = 'rating' then r.avg_rating end desc nulls last,
                    case when sort = 'name' then b.name end,
                    case when tq is not null then ts_rank(b.search, tq) end desc nulls last,
                    r.avg_rating desc nulls last,
                    b.name
            ) as ord
        from data.live_businesses b
            join data.categories c on c.id = b.category_id
            join data.buildings bl on bl.id = b.building_id
            left join data.business_ratings r on r.business_id = b.id
            left join walk on walk.building_id = b.building_id
            left join data.live_reviews mine on mine.business_id = b.id and mine.user_id = me
        where (
            raw is null
            or b.search @@ tq
            or bl.name ilike internal.like_pattern(raw)
            or c.name ilike internal.like_pattern(raw)
        )
            and (cat is null or c.kind = cat or c.slug = cat)
    )

    select
        count(*)::int,
        string_agg(
            internal.place_card(
                slug => h.slug,
                name => h.name,
                category => h.cat,
                building => h.bname,
                price => h.price,
                avg_rating => h.avg_rating,
                reviews => h.reviews,
                walk_s => h.seconds,
                my_rating => h.my_rating,
                route => h.bslug
            ),
            ''
            order by h.ord
        ) filter (where h.ord <= 60)
    into n, items
    from hits h;

    if raw is not null and cat is null then
        with walk as (
            select w.node_id as building_id, w.seconds from internal.walk_times(home) w
        )

        select
            count(*)::int,
            string_agg(
                internal.building_card(
                    slug => bl.slug,
                    name => bl.name,
                    address => bl.address,
                    places => p.n,
                    walk_s => walk.seconds
                ),
                ''
                order by case when sort = 'walk' then walk.seconds end nulls last, bl.name
            )
        into nb, bitems
        from data.buildings bl
            left join walk on walk.building_id = bl.id
            cross join lateral (select count(*)::int as n from data.live_businesses b where b.building_id = bl.id) p
        where bl.name ilike internal.like_pattern(raw) or bl.short_name ilike internal.like_pattern(raw);
    end if;

    if n = 0 and nb = 0 then
        if raw is null then
            return internal.tpl(
                template => '<p class="text-light">No {{kind}} on the map yet.</p>',
                vals => jsonb_build_object(
                    'kind', coalesce((select lower(k.label) from internal.kinds() k where k.slug = cat), 'places')
                )
            );
        end if;
        return internal.tpl(
            template => '<p class="text-light">Nothing matches &ldquo;{{q}}&rdquo;. Try a cuisine, a kind of store or a building name.</p>',
            vals => jsonb_build_object('q', raw)
        );
    end if;

    if me is null then
        hint := '<p class="text-light"><small><a href="/login?next=/places">Sign in</a> and set your building to see walking times.</small></p>';
    elsif home is null then
        hint := '<p class="text-light"><small><a href="/account">Set your building</a> to see walking times.</small></p>';
    end if;

    return hint
        || case when nb > 0
            then internal.results_section('Buildings', nb, 'building', 'buildings', bitems)
            else ''
        end
        || case when n > 0
            then internal.results_section('Places', n, 'place', 'places', items)
            else ''
        end;
end $$;
