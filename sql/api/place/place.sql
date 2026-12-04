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

    select w.seconds into walk_s from internal.walk_times(internal.my_home()) w where w.node_id = p.building_id;

    facts := concat_ws(
        '',
        case when p.hours_note is not null
            then internal.tpl(
                template => '<tr><th>Hours</th><td>{{hours}}</td></tr>',
                vals => jsonb_build_object('hours', p.hours_note)
            )
        end,
        case when p.phone is not null
            then internal.tpl(
                template => '<tr><th>Phone</th><td><a href="tel:{{number}}">{{phone}}</a></td></tr>',
                vals => jsonb_build_object(
                    'number', regexp_replace(p.phone, '[^0-9+]', '', 'g'),
                    'phone', p.phone
                )
            )
        end,
        case when internal.safe_url(p.website) is not null
            then internal.tpl(
                template => '<tr><th>Website</th><td><a href="{{url}}" rel="noopener">{{shown}}</a></td></tr>',
                vals => jsonb_build_object(
                    'url', p.website,
                    'shown', regexp_replace(p.website, '^https?://(www\.)?', '')
                )
            )
        end
    );

    return internal.page(
        title => p.name,
        body => internal.tpl(
            template => $html$
{{{close}}}
<article class="mb-8">
    <header class="mb-4">
        <h1>{{name}}</h1>
        <p class="text-light">{{category}}{{price}} · {{level}} in <a href="/buildings/{{building_slug}}">{{building}}</a></p>
        <p>{{{stars}}}</p>
    </header>
    {{{description}}}
    {{{facts}}}
    <p class="hstack"><a class="button" href="{{route_href}}">Find route</a> {{{walk}}}{{{edit}}}</p>
    <p><small><a href="{{suggest_href}}">Suggest an edit</a></small></p>
</article>
<section id="reviews">{{{reviews}}}</section>
$html$,

            vals => jsonb_build_object(
                'close', internal.panel_close(),
                'name', p.name,
                'category', p.cat,
                'price', case when p.price is not null then ' · ' || internal.price_tag(p.price) else '' end,
                'level',
                    case when p.level = p.skyway_level then 'Skyway level' else 'Level ' || p.level end
                        || coalesce(', suite ' || p.suite, ''),
                'building_slug', p.bslug,
                'building', p.bname,
                'stars', internal.stars(
                    r => (select round(avg(r.rating), 1) from data.live_reviews r where r.business_id = p.id),
                    n => (select count(*)::int from data.live_reviews r where r.business_id = p.id)
                ),
                'description',
                    case when p.description is not null
                        then internal.tpl('<p>{{text}}</p>', jsonb_build_object('text', p.description))
                        else ''
                    end,
                'facts',
                    case when facts <> ''
                        then '<table class="mb-4"><tbody>' || facts || '</tbody></table>'
                        else ''
                    end,
                'route_href', internal.route_href(p.bslug),
                'walk', internal.walk_badge(walk_s),
                'suggest_href', internal.suggest_href(place => p.slug),
                'edit',
                    case when internal.is_admin()
                        then internal.tpl(
                            template => ' <a class="button outline" href="/admin/places/{{slug}}">Edit</a>',
                            vals => jsonb_build_object('slug', p.slug)
                        )
                        else ''
                    end,
                'reviews', internal.reviews_section(p.id)
            )
        ),

        main_class => 'panel',
        map => internal.map_svg('{}', p.building_id)
    );
end $$;
