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
             internal.tpl('<li><strong>Start in <a href="/buildings/{{slug}}">{{name}}</a></strong></li>',
                          jsonb_build_object('slug', s.slug, 'name', s.name))
           else
             internal.tpl('<li>Cross {{crossing}} to <a href="/buildings/{{slug}}">{{name}}</a> {{{walk}}}{{{stairs}}}</li>',
                          jsonb_build_object(
                            'crossing', coalesce(s.crossing, 'the skyway'), 'slug', s.slug, 'name', s.name,
                            'walk', internal.badge(internal.fmt_walk(s.leg), 'secondary'),
                            'stairs', case when not s.step_free then ' ' || internal.badge('Stairs', 'warning') else '' end))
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
    html := internal.tpl($html$<section>
  <h2>Route <small class="text-light">About {{walk}} · {{hops}} {{skyways}}</small></h2>
  <ol>{{{steps}}}</ol>
</section>$html$, jsonb_build_object(
      'walk', internal.fmt_walk(greatest(total, 1)), 'hops', hops,
      'skyways', internal.plural(hops, 'skyway', 'skyways'), 'steps', html));
  end if;
end $$;
