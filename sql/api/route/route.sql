-- GET /route?start=<building>&dest=<building>  The shortest indoor walk, in a panel
-- over the map with the route drawn on it. From defaults to your building; with no
-- start, the destination is picked out on the map. The walk goes through buildings
-- that are open now when it can; when it can't, it's the shortest walk, with the
-- closed buildings marked. It never uses a skyway that's closed.

create or replace function api.route(start text default '', dest text default '')
returns api."text/html"
language plpgsql stable as $$
declare
    a      data.buildings;
    b      data.buildings;
    r      record;
    result text := '';
    ids    bigint[] := '{}'::bigint[];
begin
    if start = '' then
        select bl.slug into start from data.buildings bl where bl.id = internal.my_home();
        start := coalesce(start, '');
    end if;
    select * into a from data.buildings bl where bl.slug = start;
    select * into b from data.buildings bl where bl.slug = dest;

    if a.id is not null and b.id is not null then
        if a.id = b.id then
            result := internal.tpl(
                template => '<p class="text-light">You''re already in {{building}}.</p>',
                vals => jsonb_build_object('building', a.name)
            );
            ids := array[a.id];
        else
            r := internal.route_steps(a.id, b.id, open_only => true);
            if r.html is null then
                r := internal.route_steps(a.id, b.id, open_only => false);
            end if;
            if r.html is null then
                result := internal.tpl(
                    template => '<p class="text-light">No skyway route from {{from}} to {{to}}.{{closed}}</p>',
                    vals => jsonb_build_object(
                        'from', a.name,
                        'to', b.name,
                        'closed',
                            case when exists (
                                select 1 from data.skyway_links l where internal.link_closed(l.closed_until, now())
                            )
                                then ' Some skyways are closed right now.'
                            end
                    )
                );
            else
                result := r.html;
                ids := r.ids;
            end if;
        end if;
    end if;

    return internal.page(
        title =>
            case when a.id is not null and b.id is not null
                then a.name || ' to ' || b.name
                else 'Find a route'
            end,
        body => internal.tpl(
            template => $html$
{{{close}}}
<h1>Find a route</h1>
<form class="route-form mb-6" action="/route" method="get">
    <label>From <select name="start" required>{{{starts}}}</select></label>
    <label>To <select name="dest" required>{{{dests}}}</select></label>
    <button type="submit">Find route</button>
</form>
{{{result}}}
$html$,

            vals => jsonb_build_object(
                'close', internal.panel_close(),
                'starts', internal.building_slug_options(
                    selected => start,
                    blank =>
                        case when a.id is null and b.id is not null
                            then 'Choose the building you''re in'
                            else 'Choose a building'
                        end
                ),
                'dests', internal.building_slug_options(dest, 'Choose a building'),
                'result', result
            )
        ),

        main_class => 'panel with-map',
        map => internal.map_svg(ids, coalesce(a.id, b.id))
    );
end $$;
