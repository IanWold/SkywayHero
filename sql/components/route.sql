-- Route steps between two buildings, with each building that's closed now marked
-- and a warning over the steps when there are any.

create or replace function internal.route_steps(
  a bigint, b bigint,
  open_only boolean,   -- only through buildings open now
  out html text, out ids bigint[], out total int
)
language plpgsql stable as $$
declare
  hops   int;
  closed int;
begin
  select string_agg(case
           when s.step = 1 then
             internal.tpl('<li><strong>Start in <a href="/buildings/{{slug}}">{{name}}</a></strong>{{{closed}}}</li>',
                          jsonb_build_object('slug', s.slug, 'name', s.name, 'closed', s.closed))
           else
             internal.tpl('<li>Cross {{crossing}} to <a href="/buildings/{{slug}}">{{name}}</a> {{{walk}}}{{{closed}}}</li>',
                          jsonb_build_object(
                            'crossing', coalesce(s.crossing, 'the skyway'), 'slug', s.slug, 'name', s.name,
                            'walk', internal.badge(internal.fmt_walk(s.leg), 'secondary'),
                            'closed', s.closed))
           end, '' order by s.step),
         array_agg(s.building_id order by s.step),
         max(s.seconds),
         count(*) - 1,
         count(*) filter (where s.closed <> '')
    into html, ids, total, hops, closed
    from (select p.step, p.building_id, p.seconds,
                 p.seconds - lag(p.seconds, 1, 0) over (order by p.step) as leg,
                 bl.slug, bl.name, l.crossing,
                 case when internal.is_open(p.building_id, now()) then ''
                      else ' ' || internal.badge('Closed now', 'danger') end as closed
            from internal.walk_path(a, b, case when open_only then now() end) p
            join data.buildings bl on bl.id = p.building_id
            left join data.skyway_links l on l.id = p.link_id) s;

  if html is not null then
    html := internal.tpl($html$<section>
  <h2>Route <small class="text-light">About {{walk}} · {{hops}} {{skyways}}</small></h2>
  {{{warning}}}
  <ol>{{{steps}}}</ol>
</section>$html$, jsonb_build_object(
      'walk', internal.fmt_walk(greatest(total, 1)), 'hops', hops,
      'skyways', internal.plural(hops, 'skyway', 'skyways'),
      'warning', case when closed > 0
                      then '<div role="alert" data-variant="warning" class="mb-4"><p>Part of this route is closed right now. Check the hours of each building marked Closed now.</p></div>'
                      else '' end,
      'steps', html));
  end if;
end $$;
