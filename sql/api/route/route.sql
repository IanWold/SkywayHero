-- GET /route?start=<building>&dest=<building>  The shortest indoor walk, in a panel
-- over the map with the route drawn on it. From defaults to your building; with no
-- start, the destination is picked out on the map.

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
      result := internal.tpl('<p class="text-light">You''re already in {{building}}.</p>', jsonb_build_object('building', a.name));
      ids := array[a.id];
    else
      r := internal.route_steps(a.id, b.id, at_time, step_free <> '');
      if r.html is null then
        result := internal.tpl('<p class="text-light">No skyway route from {{from}} to {{to}}{{options}}.</p>', jsonb_build_object(
          'from', a.name, 'to', b.name,
          'options', concat_ws(' ', '',
                       case when step_free <> '' then 'without stairs' end,
                       case when at_time is not null then 'through buildings open now' end)));
      else
        result := r.html;
        ids := r.ids;
      end if;
    end if;
  end if;

  return internal.page(case when a.id is not null and b.id is not null then a.name || ' to ' || b.name
                            else 'Find a route' end, internal.tpl($html$
{{{close}}}
<h1>Find a route</h1>
<form class="route-form mb-6" action="/route" method="get">
  <label>From <select name="start" required>{{{starts}}}</select></label>
  <label>To <select name="dest" required>{{{dests}}}</select></label>
  <div class="hstack gap-4"><label><input type="checkbox" name="step_free" value="1"{{{step_free}}}> Step-free only</label><label><input type="checkbox" name="open_now" value="1"{{{open_now}}}> Only buildings open now</label></div>
  <button type="submit">Find route</button>
</form>
{{{result}}}
$html$, jsonb_build_object(
    'close', internal.panel_close(),
    'starts', internal.building_slug_options(start, case when a.id is null and b.id is not null
                                                         then 'Choose the building you''re in' else 'Choose a building' end),
    'dests', internal.building_slug_options(dest, 'Choose a building'),
    'step_free', case when step_free <> '' then ' checked' else '' end,
    'open_now', case when open_now <> '' then ' checked' else '' end,
    'result', result)),
    main_class => 'panel with-map', map => internal.map_svg(ids, coalesce(a.id, b.id)));
end $$;
