-- Building pieces.

-- A building's skyway hours for the week, today's in bold.
create or replace function internal.hours_table(b bigint) returns text
language sql stable as $$
  select case when count(bh.*) = 0
    then '<p class="text-light">Hours not known yet.</p>'
    else '<table><tbody>' || string_agg(
           case when d.dow = extract(dow from now() at time zone 'America/Chicago')
                then format('<tr aria-current="date"><th><strong>%s</strong></th><td><strong>%s</strong></td></tr>', d.label, t.hours)
                else format('<tr><th>%s</th><td>%s</td></tr>', d.label, t.hours) end,
           '' order by d.ord) || '</tbody></table>'
    end
    from (values (1, 1, 'Mon'), (2, 2, 'Tue'), (3, 3, 'Wed'), (4, 4, 'Thu'), (5, 5, 'Fri'),
                 (6, 6, 'Sat'), (7, 0, 'Sun')) d(ord, dow, label)
    left join data.building_hours bh on bh.building_id = b and bh.dow = d.dow
    cross join lateral (select case when bh.building_id is null then 'Closed'
                                    else to_char(bh.opens, 'FMHH12:MI AM') || ' – ' || to_char(bh.closes, 'FMHH12:MI AM') end
                          as hours) t
$$;
