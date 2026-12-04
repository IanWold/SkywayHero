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

    select w.seconds into walk_s from internal.walk_times(internal.my_home()) w where w.node_id = bl.id;

    select string_agg(
        internal.skyway_link_row(
            from_slug => bl.slug,
            slug => o.slug,
            name => o.name,
            crossing => n.crossings,
            walk_seconds => n.walk_seconds,
            closed_until => n.closed_until
        ),
        ''
        order by o.name
    )
    into links
    from internal.neighbours(bl.id) n
        join data.buildings o on o.id = n.building_id;

    select string_agg(
        internal.place_card(
            slug => b.slug,
            name => b.name,
            category => c.name,
            building => bl.name,
            price => b.price,
            avg_rating => r.avg_rating,
            reviews => r.reviews,
            walk_s => null,
            my_rating => mine.rating
        ),
        ''
        order by c.kind, b.name
    )
    into places
    from data.live_businesses b
        join data.categories c on c.id = b.category_id
        left join data.business_ratings r on r.business_id = b.id
        left join data.live_reviews mine on mine.business_id = b.id and mine.user_id = internal.uid()
    where b.building_id = bl.id;

    return internal.page(
        title => bl.name,
        body => internal.tpl(
            template => $html$
{{{close}}}
<header class="mb-6">
    <h1>{{name}}</h1>
    <p class="text-light">{{address}}Skyway on level {{level}}</p>
    {{{description}}}
    <p class="hstack"><a class="button" href="{{route_href}}">Find route</a> {{{walk}}}</p>
    <p><small><a href="{{suggest_href}}">Suggest an edit</a></small></p>
</header>
<section class="mb-6">
    <h2>Skyway hours {{{open_now}}}</h2>
    {{{hours}}}
</section>
<section class="mb-6">
    <h2>Connects to</h2>
    {{{links}}}
</section>
<section>
    <h2>Places in {{name}}</h2>
    {{{places}}}
</section>
$html$,

            vals => jsonb_build_object(
                'close', internal.panel_close(),
                'name', bl.name,
                'address', coalesce(bl.address || ' · ', ''),
                'level', bl.skyway_level,
                'description',
                    case when bl.description is not null
                        then internal.tpl('<p>{{text}}</p>', jsonb_build_object('text', bl.description))
                        else ''
                    end,
                'route_href', internal.route_href(bl.slug),
                'walk', internal.walk_badge(walk_s),
                'suggest_href', internal.suggest_href(building => bl.slug),
                'open_now',
                    case when internal.is_open(bl.id, now())
                        then internal.badge('Open now', 'success')
                        else internal.badge('Closed now', 'danger')
                    end,
                'hours', internal.hours_table(bl.id),
                'links', coalesce(
                    '<ul class="unstyled rows">' || links || '</ul>',
                    '<p class="text-light">No skyway connections recorded.</p>'
                ),
                'places', coalesce(
                    '<ul class="unstyled rows places">' || places || '</ul>',
                    '<p class="text-light">No places listed here yet.</p>'
                )
            )
        ),

        main_class => 'panel',
        map => internal.map_svg('{}', bl.id)
    );
end $$;
