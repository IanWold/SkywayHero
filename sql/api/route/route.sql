-- GET /route?start=<building>&dest=<building>  The shortest indoor walk.

create or replace function api.route(start text default '', dest text default '',
                                     step_free text default '', open_now text default '')
returns api."text/html"
language plpgsql stable as $$
declare
  a       data.buildings;
  b       data.buildings;
  r       record;
  at_time timestamptz := case when open_now <> '' then now() end;
  result  text := '';
  ids     bigint[] := '{}';
begin
  if start = '' then
    select bl.slug into start from data.buildings bl where bl.id = internal.my_home();
    start := coalesce(start, '');
  end if;
  select * into a from data.buildings bl where bl.slug = start;
  select * into b from data.buildings bl where bl.slug = dest;

  if a.id is not null and b.id is not null then
    if a.id = b.id then
      result := format('<p class="total">You''re already in %s.</p>', internal.h(a.name));
      ids := array[a.id];
    else
      r := internal.route_steps(a.id, b.id, at_time, step_free <> '');
      if r.html is null then
        result := format('<p class="empty">No skyway route from %s to %s%s.</p>',
                         internal.h(a.name), internal.h(b.name),
                         concat_ws(' ', '',
                           case when step_free <> '' then 'without stairs' end,
                           case when at_time is not null then 'through buildings open now' end));
      else
        result := r.html;
        ids := r.ids;
      end if;
    end if;
  end if;

  return internal.page('Route', format($html$
<section class="page-head">
  <h1>Route</h1>
  <p class="lead">The shortest indoor walk between two buildings.</p>
</section>
<form class="route-form card" action="/route" method="get">
  <label>From <select name="start" required>%s</select></label>
  <label>To <select name="dest" required>%s</select></label>
  <label class="check"><input type="checkbox" name="step_free" value="1"%s> Step-free only</label>
  <label class="check"><input type="checkbox" name="open_now" value="1"%s> Only buildings open now</label>
  <button type="submit">Find route</button>
</form>
<div class="route-result">%s</div>
<div class="mapwrap">%s</div>$html$,
    internal.building_slug_options(start, 'Choose a building'),
    internal.building_slug_options(dest, 'Choose a building'),
    case when step_free <> '' then ' checked' else '' end,
    case when open_now <> '' then ' checked' else '' end,
    result,
    coalesce(internal.map_svg(ids, a.id), '')), 'route');
end $$;
