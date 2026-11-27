-- GET /rpc/lunch_body?code=<code>  The live part of a plan; refetched on SSE events.

-- The live part of the plan page.
create or replace function api.lunch_body(code text) returns api."text/html"
language plpgsql stable as $$
declare
  p          data.lunch_plans := internal.my_plan(code);
  me         bigint := internal.uid();
  is_owner   boolean;
  owner_name text;
  n_people   int;
  people     text;
  missing    text;
  n_sugg     int := 0;
  sugg       text;
  decided    text := '';
  activity   text;
  invites    text;
  vals       text;
begin
  if p.id is null then
    return '<p class="empty">You''re not part of this lunch.</p>';
  end if;
  is_owner := p.owner_id = me;
  vals := format('{"code": "%s"}', p.code);
  select internal.h(u.display_name) into owner_name from data.users u where u.id = p.owner_id;

  -- Who's coming
  select count(*)::int,
         string_agg(case
           when lp.user_id = me then format(
             '<li class="me"><span class="avatar">%s</span><span class="who"><strong>You</strong>%s</span>'
             '<label class="start">from <select name="building_id" hx-post="/rpc/lunch_set_start" hx-vals=''%s'' '
             'hx-trigger="change" hx-target="#plan">%s</select></label></li>',
             internal.h(upper(left(u.display_name, 1))),
             case when lp.user_id = p.owner_id then ' <span class="muted small">organizer</span>' else '' end,
             vals, internal.building_options(lp.start_building_id, 'Choose where you start'))
           else format(
             '<li><span class="avatar">%s</span><span class="who"><strong>%s</strong>%s</span><span class="muted">%s</span></li>',
             internal.h(upper(left(u.display_name, 1))), internal.h(u.display_name),
             case when lp.user_id = p.owner_id then ' <span class="muted small">organizer</span>' else '' end,
             coalesce('from ' || internal.h(bl.name), 'start not set'))
           end, '' order by lp.joined_at),
         string_agg(internal.h(u.display_name), ', ' order by lp.joined_at) filter (where lp.start_building_id is null)
    into n_people, people, missing
    from data.lunch_participants lp
    join data.users u on u.id = lp.user_id
    left join data.buildings bl on bl.id = lp.start_building_id
   where lp.plan_id = p.id;

  select string_agg(internal.h(i.email), ', ' order by i.at) into invites
    from data.lunch_invites i where i.plan_id = p.id;

  -- Where to: suggestions plus anything already voted for
  if p.status = 'open' then
    with s as (
      select * from internal.lunch_suggestions(p.id)
    ), v as (
      select lv.business_id, count(*)::int as n,
             string_agg(internal.h(u.display_name), ', ' order by lv.at) as names,
             bool_or(lv.user_id = me) as mine
        from data.lunch_votes lv
        join data.users u on u.id = lv.user_id
       where lv.plan_id = p.id
       group by lv.business_id
    ), c as (
      select coalesce(s.business_id, v.business_id) as bid, s.max_seconds,
             coalesce(v.n, 0) as votes, v.names, coalesce(v.mine, false) as mine
        from s full join v on v.business_id = s.business_id
    ), ranked as (
      select c.*, b.slug, b.name, b.price, cat.name as cat, bl.name as bname, r.avg_rating,
             row_number() over (order by c.votes desc, c.max_seconds nulls last,
                                         r.avg_rating desc nulls last, b.name) as ord
        from c
        join data.live_businesses b on b.id = c.bid
        join data.categories cat on cat.id = b.category_id
        join data.buildings bl on bl.id = b.building_id
        left join data.business_ratings r on r.business_id = b.id
    )
    select count(*)::int,
           string_agg(format(
             '<li%s><div class="s-main"><a href="/places/%s">%s</a>'
             '<span class="muted small">%s%s · %s</span>'
             '<span class="s-facts">%s · %s</span></div>'
             '<div class="s-votes"><span><strong>%s</strong> %s</span>%s</div>'
             '<div class="s-act"><button class="small%s" aria-pressed="%s" hx-post="/rpc/lunch_vote" hx-target="#plan" '
             'hx-vals=''{"code": "%s", "business_id": %s}''>%s</button>%s</div></li>',
             case when mine then ' class="mine"' else '' end,
             slug, internal.h(name), internal.h(cat),
             case when price is not null then ' · ' || internal.price_tag(price) else '' end, internal.h(bname),
             case when max_seconds is null then '<span class="muted">Too far for someone</span>'
                  else format('<span class="walk">%s</span> <span class="muted">longest walk</span>', internal.fmt_walk(max_seconds)) end,
             internal.stars(avg_rating),
             votes, case when votes = 1 then 'vote' else 'votes' end,
             coalesce('<span class="muted small voters">' || names || '</span>', ''),
             case when mine then ' on' else ' ghost' end, case when mine then 'true' else 'false' end, p.code, bid,
             case when mine then 'Voted' else 'Vote' end,
             case when is_owner then format(
               ' <button class="small ghost" hx-post="/rpc/lunch_decide" hx-target="#plan" '
               'hx-vals=''{"code": "%s", "business_id": %s}'' hx-confirm="Pick %s for everyone?">Pick</button>',
               p.code, bid, internal.h(name)) else '' end),
           '' order by ord) filter (where ord <= 15)
      into n_sugg, sugg
      from ranked;
  end if;

  -- The decision, with everyone's walk
  if p.status = 'decided' then
    select format($html$
<section class="card decided">
  <p class="eyebrow">We're going to</p>
  <h2><a href="/places/%s">%s</a></h2>
  <p class="meta">%s · in <a href="/buildings/%s">%s</a></p>
  <ul class="walks">%s</ul>
  %s
</section>$html$,
      b.slug, internal.h(b.name), internal.h(c.name), bl.slug, internal.h(bl.name),
      (select string_agg(case
                when lp.start_building_id is null then format('<li><strong>%s</strong> <span class="muted">hasn''t set a start</span></li>',
                                                              internal.h(u.display_name))
                when w.seconds is null then format('<li><strong>%s</strong> <span class="muted">no skyway route from %s</span></li>',
                                                   internal.h(u.display_name), internal.h(sb.name))
                else format('<li><strong>%s</strong> %s from %s · <a href="/route?start=%s&amp;dest=%s">route</a></li>',
                            internal.h(u.display_name), internal.fmt_walk(w.seconds), internal.h(sb.name), sb.slug, bl.slug)
              end, '' order by lp.joined_at)
         from data.lunch_participants lp
         join data.users u on u.id = lp.user_id
         left join data.buildings sb on sb.id = lp.start_building_id
         left join lateral (select tw.seconds from internal.walk_times(lp.start_building_id, p.lunch_at) tw
                             where tw.building_id = b.building_id) w on true
        where lp.plan_id = p.id),
      case when is_owner then format('<button class="small ghost" hx-post="/rpc/lunch_reopen" hx-target="#plan" hx-vals=''%s''>Reopen voting</button>', vals)
           else '' end)
      into decided
      from data.businesses b
      join data.categories c on c.id = b.category_id
      join data.buildings bl on bl.id = b.building_id
     where b.id = p.decided_business_id;
  end if;

  select string_agg(x.html, '' order by x.id desc) into activity
    from (select e.id, internal.describe_event(e) as html
            from data.events e
           where e.stream = 'lunch:' || p.id
           order by e.id desc limit 25) x;

  return format($html$
<header class="plan-head">
  <p class="eyebrow">Lunch plan %1$s</p>
  <h1>%2$s</h1>
  <p class="meta">%3$s · walk up to %4$s min · organized by %5$s</p>
  <div class="share"><span class="muted">Invite link</span> <code>/lunch/%6$s</code>
    <button class="small ghost" data-copy-path="/lunch/%6$s">Copy</button></div>
</header>
<div class="grid two plan-grid">
  <div>
    %7$s%8$s
  </div>
  <div>
    <section class="card">
      <h2>Who's coming <span class="muted">(%9$s)</span></h2>
      <ul class="people">%10$s</ul>
      %11$s
      %12$s
    </section>
    %13$s
    <section class="card">
      <h2>Activity</h2>
      <ul class="activity">%14$s</ul>
    </section>
    <p class="plan-actions">%15$s</p>
  </div>
</div>$html$,
    internal.status_badge(p.status),
    internal.h(p.title),
    internal.fmt_when(p.lunch_at), p.max_walk_minutes, owner_name,
    p.code,
    decided,
    case
      when p.status = 'cancelled' then '<section class="card"><p class="empty">This lunch was cancelled.</p></section>'
      when p.status = 'decided' then ''
      when n_sugg = 0 then format('<section class="card"><h2>Where to?</h2><p class="empty">%s</p></section>',
        case when (select count(*) from data.lunch_participants lp where lp.plan_id = p.id and lp.start_building_id is not null) = 0
             then 'Set where you''re starting from, and suggestions appear here.'
             else format('Nothing is within %s minutes of everyone. Try a longer walk in the details below.', p.max_walk_minutes) end)
      else format($t$<section class="card">
      <h2>Where to? <span class="muted">within %s min of everyone</span></h2>
      <p class="hint">Fairest walks first: ranked by votes, then by the longest walk anyone has.</p>
      <ul class="suggest">%s</ul>
      </section>$t$, p.max_walk_minutes, sugg)
    end,
    n_people, people,
    case when missing is not null then
      format('<p class="hint">%s %s set a starting building yet, so suggestions don''t count them.</p>',
             missing, case when missing like '%,%' then 'haven''t' else 'hasn''t' end) else '' end,
    format($f$<form class="invite" hx-post="/rpc/lunch_invite" hx-target="#plan">
        <input type="hidden" name="code" value="%s">
        <input type="email" name="email" placeholder="coworker@example.com" required aria-label="Email to invite">
        <button type="submit" class="small">Invite</button>
      </form>%s$f$, p.code, coalesce('<p class="muted small">Invited: ' || invites || '</p>', '')),
    case when p.status = 'cancelled' then '' else format($d$<details class="card">
      <summary>Change details</summary>
      <form class="stack" hx-post="/rpc/lunch_update" hx-target="#plan">
        <input type="hidden" name="code" value="%s">
        <input type="hidden" name="version" value="%s">
        <label>Title <input name="title" value="%s" required maxlength="80"></label>
        <div class="row">
          <label>Day <input type="date" name="day" value="%s" required></label>
          <label>Time <input type="time" name="lunch_time" value="%s" step="300" required></label>
          <label>Walk at most <select name="max_walk">%s</select></label>
        </div>
        <button type="submit" class="small">Save details</button>
      </form>
    </details>$d$, p.code, p.version, internal.h(p.title),
      (p.lunch_at at time zone 'America/Chicago')::date,
      to_char(p.lunch_at at time zone 'America/Chicago', 'HH24:MI'),
      internal.walk_options(p.max_walk_minutes)) end,
    coalesce(activity, ''),
    case
      when p.status = 'cancelled' then ''
      when is_owner then format('<button class="linklike danger" hx-post="/rpc/lunch_cancel" hx-target="#plan" hx-vals=''%s'' hx-confirm="Cancel this lunch for everyone?">Cancel lunch</button>', vals)
      else format('<button class="linklike danger" hx-post="/rpc/lunch_leave" hx-vals=''%s'' hx-confirm="Leave this lunch?">Leave this lunch</button>', vals)
    end);
end $$;
