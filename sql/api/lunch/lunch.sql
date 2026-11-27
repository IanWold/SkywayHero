-- GET /lunch/<code>  A lunch plan (an invite card if you haven't joined).

create or replace function api.lunch(code text) returns api."text/html"
language plpgsql stable as $$
declare
  p data.lunch_plans;
  t record;
begin
  if internal.uid() is null then
    return internal.page('Lunch', internal.login_prompt('join this lunch', '/lunch/' || code), 'lunch');
  end if;

  p := internal.my_plan(code);
  if p.id is null then
    select * into t from internal.plan_teaser(code);
    if not found then
      return internal.not_found('lunch plan');
    end if;
    return internal.page(t.title, format($html$
<section class="card center narrow">
  <p class="eyebrow">%s invited you to lunch</p>
  <h1>%s</h1>
  <p class="meta">%s · %s %s so far</p>
  %s
</section>$html$,
      internal.h(t.organizer), internal.h(t.title), internal.fmt_when(t.lunch_at),
      t.people, case when t.people = 1 then 'person' else 'people' end,
      case when t.status = 'cancelled' then '<p class="empty">This lunch was cancelled.</p>'
           else format('<button class="button" hx-post="/rpc/lunch_join" hx-vals=''{"code": "%s"}''>Join this lunch</button>',
                       internal.h(code)) end), 'lunch');
  end if;

  -- Subscribe to this plan's topic; on "changed", refetch the body from the primary.
  return internal.page(p.title, format($html$
<div class="lunch" hx-ext="sse" sse-connect="/.well-known/mercure?match=lunch/%s">
  <div id="plan" hx-get="/rpc/lunch_body?code=%s" hx-trigger="sse:changed" hx-headers='{"X-Fresh": "1"}'>%s</div>
</div>$html$, p.id, p.code, api.lunch_body(code)), 'lunch');
end $$;
