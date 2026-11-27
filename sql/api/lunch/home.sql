-- GET /lunch  Your lunch plans, and the form to start one.

create or replace function api.lunch_home() returns api."text/html"
language plpgsql stable as $$
declare
  upcoming text;
  past     text;
begin
  if internal.uid() is null then
    return internal.page('Lunch', internal.login_prompt('plan lunch with coworkers', '/lunch'), 'lunch');
  end if;

  -- Row-level security: only plans you take part in are visible.
  select string_agg(internal.plan_row(p), '' order by p.lunch_at) into upcoming
    from data.lunch_plans p
   where p.lunch_at >= now() - interval '3 hours' and p.status <> 'cancelled';
  select string_agg(internal.plan_row(p), '' order by p.lunch_at desc) into past
    from (select * from data.lunch_plans p
           where p.lunch_at < now() - interval '3 hours' or p.status = 'cancelled'
           order by p.lunch_at desc limit 10) p;

  return internal.page('Lunch', format($html$
<section class="page-head">
  <h1>Group lunch</h1>
  <p class="lead">Start a plan, send the link to coworkers, and SkywayHero suggests places that are a fair walk for everyone. Vote, pick, go.</p>
</section>
<div class="grid two">
  <form class="card stack" hx-post="/rpc/lunch_create">
    <h2>Start a lunch</h2>
    <input type="hidden" name="request_key" value="%s">
    <label>What's the occasion? <input name="title" value="Lunch" required maxlength="80"></label>
    <div class="row">
      <label>Day <input type="date" name="day" value="%s" required></label>
      <label>Time <input type="time" name="lunch_time" value="11:45" step="300" required></label>
      <label>Walk at most <select name="max_walk">%s</select></label>
    </div>
    <button type="submit">Start planning</button>
  </form>
  <section class="card">
    <h2>Coming up</h2>
    %s
    %s
  </section>
</div>$html$,
    gen_random_uuid(),
    (now() at time zone 'America/Chicago')::date,
    internal.walk_options(10),
    coalesce('<ul class="rows">' || upcoming || '</ul>', '<p class="empty">Nothing planned yet.</p>'),
    coalesce('<h3>Earlier</h3><ul class="rows past">' || past || '</ul>', '')), 'lunch');
end $$;
