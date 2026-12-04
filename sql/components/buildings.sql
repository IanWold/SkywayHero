-- Building pieces.

-- A building's skyway hours for the week, today's in bold.
create or replace function internal.hours_table(b bigint) returns text
language sql stable as $$
    select case when count(bh.*) = 0
        then '<p class="text-light">Hours not known yet.</p>'
        else '<table><tbody>'
            || string_agg(
                internal.tpl(
                    template =>
                        case when d.dow = extract(dow from now() at time zone 'America/Chicago')
                            then '<tr aria-current="date"><th><strong>{{day}}</strong></th><td><strong>{{hours}}</strong></td></tr>'
                            else '<tr><th>{{day}}</th><td>{{hours}}</td></tr>'
                        end,
                    vals => jsonb_build_object('day', d.label, 'hours', t.hours)
                ),
                ''
                order by d.ord
            )
            || '</tbody></table>'
    end
    from (
        values (1, 1, 'Mon'), (2, 2, 'Tue'), (3, 3, 'Wed'), (4, 4, 'Thu'), (5, 5, 'Fri'), (6, 6, 'Sat'), (7, 0, 'Sun')
    ) d(ord, dow, label)
        left join data.building_hours bh on bh.building_id = b and bh.dow = d.dow
        cross join lateral (
            select case when bh.building_id is null
                then 'Closed'
                else to_char(bh.opens, 'FMHH12:MI AM') || ' – ' || to_char(bh.closes, 'FMHH12:MI AM')
            end as hours
        ) t
$$;

-- A skyway from a building, in its Connects to list: the building it leads to, the
-- crossings on the way (internal.neighbours), the walk or when it reopens, and a
-- link to report a problem with it.
create or replace function internal.skyway_link_row(
    from_slug text,
    slug text,
    name text,
    crossing text,
    walk_seconds int,
    closed_until date
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li class="hstack justify-between">
    <span class="vstack gap-1">
        <a href="/buildings/{{slug}}"><strong>{{name}}</strong></a>
        <small class="text-light">{{crossing}}</small>
    </span>
    <span class="hstack gap-1">
        {{{walk}}}
        <a class="button ghost icon small" href="{{report_href}}" aria-label="Report a problem with the skyway to {{name}}">{{{flag}}}</a>
    </span>
</li>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'crossing', coalesce(crossing, 'Skyway'),
            'walk',
                case when closed_until is not null
                    then internal.badge(internal.closed_label(closed_until), 'danger')
                    else internal.badge(internal.fmt_walk(walk_seconds), 'secondary')
                end,
            'report_href', internal.suggest_href(building => from_slug, to_building => slug),
            'flag', internal.icon('flag')
        )
    )
$$;
