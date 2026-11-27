-- Route steps between two buildings.

create or replace function internal.route_steps(
  a bigint, b bigint, at_time timestamptz, step_free_only boolean,
  out html text, out ids bigint[], out total int
)
language plpgsql stable as $$
declare
  hops int;
begin
  select string_agg(case
           when s.step = 1 then
             format('<li class="start"><strong>Start in <a href="/buildings/%s">%s</a></strong></li>',
                    s.slug, internal.h(s.name))
           else
             format('<li>Cross %s to <a href="/buildings/%s">%s</a><span class="walk">%s</span>%s</li>',
                    internal.h(coalesce(s.crossing, 'the skyway')), s.slug, internal.h(s.name),
                    internal.fmt_walk(s.leg), case when not s.step_free then '<span class="badge warn">Stairs</span>' else '' end)
           end, '' order by s.step),
         array_agg(s.building_id order by s.step),
         max(s.seconds),
         count(*) - 1
    into html, ids, total, hops
    from (select p.step, p.building_id, p.seconds,
                 p.seconds - lag(p.seconds, 1, 0) over (order by p.step) as leg,
                 bl.slug, bl.name, l.crossing, coalesce(l.step_free, true) as step_free
            from internal.walk_path(a, b, at_time, step_free_only) p
            join data.buildings bl on bl.id = p.building_id
            left join data.skyway_links l on l.id = p.link_id) s;

  if html is not null then
    html := format('<p class="total">About <strong>%s</strong> · %s %s</p><ol class="steps">%s</ol>',
                   internal.fmt_walk(greatest(total, 1)), hops, case when hops = 1 then 'skyway' else 'skyways' end, html);
  end if;
end $$;
