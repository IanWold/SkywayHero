-- Building pieces.

-- A building's skyway hours for the week, today's in bold.
create or replace function internal.hours_table(b bigint) returns text
language sql stable as $$
  select case when count(bh.*) = 0
    then '<p class="text-light">Hours not known yet.</p>'
    else '<table><tbody>' || string_agg(
           internal.tpl(case when d.dow = extract(dow from now() at time zone 'America/Chicago')
                             then '<tr aria-current="date"><th><strong>{{day}}</strong></th><td><strong>{{hours}}</strong></td></tr>'
                             else '<tr><th>{{day}}</th><td>{{hours}}</td></tr>' end,
                        jsonb_build_object('day', d.label, 'hours', t.hours)),
           '' order by d.ord) || '</tbody></table>'
    end
    from (values (1, 1, 'Mon'), (2, 2, 'Tue'), (3, 3, 'Wed'), (4, 4, 'Thu'), (5, 5, 'Fri'),
                 (6, 6, 'Sat'), (7, 0, 'Sun')) d(ord, dow, label)
    left join data.building_hours bh on bh.building_id = b and bh.dow = d.dow
    cross join lateral (select case when bh.building_id is null then 'Closed'
                                    else to_char(bh.opens, 'FMHH12:MI AM') || ' – ' || to_char(bh.closes, 'FMHH12:MI AM') end
                          as hours) t
$$;

-- A skyway from a building, in its Connects to list: the building it leads to, the
-- crossing, the walk, and whether it has stairs or hasn't been checked yet.
create or replace function internal.skyway_link_row(
  slug text, name text, crossing text, walk_seconds int, step_free boolean, verified boolean
) returns text
language sql stable as $$
  select internal.tpl($html$
<li class="hstack justify-between">
  <span class="vstack gap-1">
    <a href="/buildings/{{slug}}"><strong>{{name}}</strong></a>
    <small class="text-light">{{crossing}}</small>
  </span>
  <span class="hstack gap-2">{{{walk}}}{{{stairs}}}{{{unverified}}}</span>
</li>$html$, jsonb_build_object(
    'slug', slug,
    'name', name,
    'crossing', coalesce(crossing, 'Skyway'),
    'walk', internal.badge(internal.fmt_walk(walk_seconds), 'secondary'),
    'stairs', case when not step_free then internal.badge('Stairs', 'warning') else '' end,
    'unverified', case when not verified then '<span class="badge outline">Unverified</span>' else '' end))
$$;
