-- Building pieces.

create or replace function internal.hours_table(b bigint) returns text
language sql stable as $$
  select case when count(bh.*) = 0
    then '<p class="muted">Hours not known yet.</p>'
    else '<table class="hours">' || string_agg(format('<tr%s><th>%s</th><td>%s</td></tr>',
           case when d.dow = extract(dow from now() at time zone 'America/Chicago') then ' class="today"' else '' end,
           d.label,
           case when bh.building_id is null then 'Closed'
                else to_char(bh.opens, 'FMHH12:MI AM') || ' – ' || to_char(bh.closes, 'FMHH12:MI AM') end),
           '' order by d.ord) || '</table>'
    end
    from (values (1, 1, 'Mon'), (2, 2, 'Tue'), (3, 3, 'Wed'), (4, 4, 'Thu'), (5, 5, 'Fri'),
                 (6, 6, 'Sat'), (7, 0, 'Sun')) d(ord, dow, label)
    left join data.building_hours bh on bh.building_id = b and bh.dow = d.dow
$$;
