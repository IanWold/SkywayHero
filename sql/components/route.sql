-- Route steps between two buildings, with each building that's closed now marked
-- and a warning over the steps when there are any. A step goes from one building to
-- the next, through any junctions between them, and names each crossing on the way.
-- `ids` is the whole path, junctions included, for the map.

create or replace function internal.route_steps(
    a bigint,
    b bigint,
    open_only boolean,   -- only through buildings open now
    out html text,
    out ids bigint[],
    out total int
)
language plpgsql stable as $$
declare
    hops   int;
    closed int;
begin
    with path as (
        -- each node on the way, and the step it belongs to:
        -- a junction goes with the building after it (leg = the number of buildings before it)
        select
            p.step,
            p.node_id,
            p.seconds,
            l.crossing,
            bl.slug,
            bl.name,
            count(bl.id) over (order by p.step rows between unbounded preceding and 1 preceding) as leg
        from internal.walk_path(a, b, case when open_only then now() end) p
            left join data.buildings bl on bl.id = p.node_id
            left join data.skyway_links l on l.id = p.link_id
    ),

    crossings as (
        -- a step's crossings in order, each named once though a tunnel may run on
        -- through junctions under the same name
        select c.leg, string_agg(c.crossing, ', then ' order by c.step) as crossings
        from (
            select leg, step, crossing, crossing is distinct from lag(crossing) over (partition by leg order by step) as is_new
            from path
            where crossing is not null
        ) c
        where c.is_new
        group by c.leg
    ),

    steps as (
        select
            p.leg,
            p.slug,
            p.name,
            p.seconds,
            c.crossings,
            p.seconds - lag(p.seconds, 1, 0) over (order by p.leg) as walk,
            case when internal.is_open(p.node_id, now())
                then ''
                else ' ' || internal.badge('Closed now', 'danger')
            end as closed
        from path p
            left join crossings c on c.leg = p.leg
        where p.slug is not null
    )

    select
        string_agg(
            case when s.leg = 0
                then internal.tpl(
                    template => '<li><strong>Start in <a href="/buildings/{{slug}}">{{name}}</a></strong>{{{closed}}}</li>',
                    vals => jsonb_build_object(
                        'slug', s.slug,
                        'name', s.name,
                        'closed', s.closed
                    )
                )
                else internal.tpl(
                    template => '<li>Cross {{crossings}} to <a href="/buildings/{{slug}}">{{name}}</a> {{{walk}}}{{{closed}}}</li>',
                    vals => jsonb_build_object(
                        'crossings', coalesce(s.crossings, 'the skyway'),
                        'slug', s.slug,
                        'name', s.name,
                        'walk', internal.badge(internal.fmt_walk(s.walk), 'secondary'),
                        'closed', s.closed
                    )
                )
            end,
            ''
            order by s.leg
        ),
        (select array_agg(p.node_id order by p.step) from path p),
        max(s.seconds),
        count(*) - 1,
        count(*) filter (where s.closed <> '')
    into html, ids, total, hops, closed
    from steps s;

    if html is not null then
        html := internal.tpl(
            template => $html$<section>
    <h2>Route <small class="text-light">About {{walk}} · {{hops}} {{skyways}}</small></h2>
    {{{warning}}}
    <ol>{{{steps}}}</ol>
</section>$html$,

            vals => jsonb_build_object(
                'walk', internal.fmt_walk(greatest(total, 1)),
                'hops', hops,
                'skyways', internal.plural(hops, 'skyway', 'skyways'),
                'warning',
                    case when closed > 0
                        then '<div role="alert" data-variant="warning" class="mb-4"><p>Part of this route is closed right now. Check the hours of each building marked Closed now.</p></div>'
                        else ''
                    end,
                'steps', html
            )
        );
    end if;
end $$;
