-- GET /lunch/<code>  A lunch plan (an invite card if you haven't joined).

create or replace function api.lunch(code text) returns api."text/html"
language plpgsql stable as $$
declare
  p data.lunch_plans;
  t record;
begin
  if internal.uid() is null then
    return internal.page('Lunch', internal.login_prompt('join this lunch', '/lunch/' || code));
  end if;

  p := internal.my_plan(code);
  if p.id is null then
    select * into t from internal.plan_teaser(code);
    if not found then
      return internal.not_found('lunch plan');
    end if;
    return internal.page(t.title, format($html$
<div class="row"><section class="card col-6 offset-3 align-center">
  <p class="hstack justify-center gap-2 mb-2"><small class="text-light">%s invited you to lunch</small></p>
  <h1 class="mt-2">%s</h1>
  <p class="text-light">%s · %s %s so far</p>
  %s
</section></div>$html$,
      internal.h(t.organizer), internal.h(t.title), internal.fmt_when(t.lunch_at),
      t.people, case when t.people = 1 then 'person' else 'people' end,
      case when t.status = 'cancelled' then '<p class="text-light">This lunch was cancelled.</p>'
           else format('<button hx-post="/rpc/lunch_join" hx-vals=''{"code": "%s"}''>Join this lunch</button>',
                       internal.h(code)) end));
  end if;

  -- Subscribe to this plan's topic; on "changed", refetch the body from the primary.
  -- Not while you're editing the details in the header, which the refetch would
  -- wipe: Save and Cancel bring the plan up to date afterwards.
  return internal.page(p.title, format($html$
<div class="lunch" hx-ext="sse" sse-connect="/.well-known/mercure?match=lunch/%s">
  <div id="plan" hx-get="/rpc/lunch_body?code=%s" hx-trigger="sse:changed[!document.querySelector('#plan .plan-edit')]" hx-headers='{"X-Fresh": "1"}'>%s</div>
</div>$html$, p.id, p.code, api.lunch_body(code)));
end $$;
