-- GET /rpc/lunch_body?code=<code>  The live part of a plan; refetched on SSE events.

-- The live part of the plan page.
create or replace function api.lunch_body(code text) returns api."text/html"
language plpgsql stable as $$
declare
  p          data.lunch_plans := internal.my_plan(code);
  me         bigint := internal.uid();
  is_owner   boolean;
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
    return '<p class="text-light">You''re not part of this lunch.</p>';
  end if;
  is_owner := p.owner_id = me;
  vals := format('{"code": "%s"}', p.code);

  -- Who's coming
  select count(*)::int,
         string_agg(case
           when lp.user_id = me then format(
             '<li class="hstack">%s<span><strong>You</strong>%s</span>'
             '<fieldset class="group w-100"><label for="lunch-start">from</label><select id="lunch-start" name="building_id" '
             'hx-post="/rpc/lunch_set_start" hx-vals=''%s'' hx-trigger="change" hx-target="#plan">%s</select></fieldset></li>',
             internal.avatar(u.display_name),
             case when lp.user_id = p.owner_id then ' <small class="text-light">organizer</small>' else '' end,
             vals, internal.building_options(lp.start_building_id, 'Choose where you start'))
           else format(
             '<li class="hstack">%s<span class="vstack gap-1"><span><strong>%s</strong>%s</span><small class="text-light">%s</small></span></li>',
             internal.avatar(u.display_name), internal.h(u.display_name),
             case when lp.user_id = p.owner_id then ' <small class="text-light">organizer</small>' else '' end,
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
             array_agg(u.display_name order by lv.at) as names,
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
             '<li class="hstack justify-between"><span class="vstack gap-1"><a href="/places/%s"><strong>%s</strong></a>'
             '<small class="text-light">%s%s · %s</small><small class="hstack gap-2">%s · %s</small></span>'
             '<span class="hstack gap-2"><small class="text-light"><strong>%s</strong> %s</small>%s'
             '<button class="%s" aria-pressed="%s" hx-post="/rpc/lunch_vote" hx-target="#plan" '
             'hx-vals=''{"code": "%s", "business_id": %s}''>%s</button>%s</span></li>',
             slug, internal.h(name), internal.h(cat),
             case when price is not null then ' · ' || internal.price_tag(price) else '' end, internal.h(bname),
             case when max_seconds is null then '<span class="text-light">Too far for someone</span>'
                  else format('<span class="badge" data-variant="secondary">%s longest walk</span>', internal.fmt_walk(max_seconds)) end,
             internal.stars(avg_rating),
             votes, case when votes = 1 then 'vote' else 'votes' end,
             case when names is not null then internal.avatars(names, 'Votes from ' || internal.and_list(names)) else '' end,
             case when mine then 'small' else 'outline small' end, case when mine then 'true' else 'false' end, p.code, bid,
             case when mine then 'Voted' else 'Vote' end,
             case when is_owner then format(
               ' <button class="outline small" hx-post="/rpc/lunch_decide" hx-target="#plan" '
               'hx-vals=''{"code": "%s", "business_id": %s}'' hx-confirm="Pick %s for everyone?">Pick</button>',
               p.code, bid, internal.h(name)) else '' end),
           '' order by ord) filter (where ord <= 15)
      into n_sugg, sugg
      from ranked;
  end if;

  -- The decision, with everyone's walk
  if p.status = 'decided' then
    select format($html$
<section class="card">
  <p class="hstack gap-2 mb-2"><small class="text-light">We're going to</small></p>
  <h2 class="mt-2"><a href="/places/%s">%s</a></h2>
  <p class="text-light">%s · in <a href="/buildings/%s">%s</a></p>
  <ul class="unstyled vstack gap-2">%s</ul>
  %s
</section>$html$,
      b.slug, internal.h(b.name), internal.h(c.name), bl.slug, internal.h(bl.name),
      (select string_agg(format('<li class="hstack gap-2">%s<span><strong>%s</strong> %s</span></li>',
                internal.avatar(u.display_name), internal.h(u.display_name),
                case
                  when lp.start_building_id is null then '<span class="text-light">hasn''t set a start</span>'
                  when w.seconds is null then format('<span class="text-light">no skyway route from %s</span>', internal.h(sb.name))
                  else format('%s from %s · <a href="/route?start=%s&amp;dest=%s">route</a>',
                              internal.fmt_walk(w.seconds), internal.h(sb.name), sb.slug, bl.slug)
                end), '' order by lp.joined_at)
         from data.lunch_participants lp
         join data.users u on u.id = lp.user_id
         left join data.buildings sb on sb.id = lp.start_building_id
         left join lateral (select tw.seconds from internal.walk_times(lp.start_building_id, p.lunch_at) tw
                             where tw.building_id = b.building_id) w on true
        where lp.plan_id = p.id),
      case when is_owner then format('<button class="outline small" hx-post="/rpc/lunch_reopen" hx-target="#plan" hx-vals=''%s''>Reopen voting</button>', vals)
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

  return internal.plan_head(p) || format($html$
<div class="row">
  <div class="col-7 vstack gap-4">
    %1$s%2$s
  </div>
  <div class="col-5 vstack gap-4">
    <section class="card">
      <h2>Who's coming <small class="text-light">(%3$s)</small></h2>
      <ul class="unstyled vstack">%4$s</ul>
      %5$s
      %6$s
    </section>
    <section class="card">
      <h2>Activity</h2>
      <ul class="unstyled vstack gap-2 activity">%7$s</ul>
    </section>
    <p class="align-right">%8$s</p>
  </div>
</div>$html$,
    decided,
    case
      when p.status = 'cancelled' then '<section class="card"><p class="text-light">This lunch was cancelled.</p></section>'
      when p.status = 'decided' then ''
      when n_sugg = 0 then format('<section class="card"><h2>Where to?</h2><p class="text-light">%s</p></section>',
        case when (select count(*) from data.lunch_participants lp where lp.plan_id = p.id and lp.start_building_id is not null) = 0
             then 'Set where you''re starting from, and suggestions appear here.'
             else format('Nothing is within %s minutes of everyone. To allow a longer walk, edit the details at the top.', p.max_walk_minutes) end)
      else format($t$<section class="card">
      <h2>Where to? <small class="text-light">within %s min of everyone</small></h2>
      <p class="text-light"><small>Fairest walks first: ranked by votes, then by the longest walk anyone has.</small></p>
      <ul class="unstyled rows">%s</ul>
      </section>$t$, p.max_walk_minutes, sugg)
    end,
    n_people, people,
    case when missing is not null then
      format('<p class="text-light"><small>%s %s set a starting building yet, so suggestions don''t count them.</small></p>',
             missing, case when missing like '%,%' then 'haven''t' else 'hasn''t' end) else '' end,
    format($f$<form class="mt-4" hx-post="/rpc/lunch_invite" hx-target="#plan" autocomplete="off">
        <input type="hidden" name="code" value="%s">
        <fieldset class="group">
          <input type="email" name="email" placeholder="coworker@example.com" required aria-label="Email to invite">
          <button type="submit">Invite</button>
        </fieldset>
      </form>%s$f$, p.code, coalesce('<p class="text-light"><small>Invited: ' || invites || '</small></p>', '')),
    coalesce(activity, ''),
    case
      when p.status = 'cancelled' then ''
      when is_owner then format('<button class="outline small" data-variant="danger" hx-post="/rpc/lunch_cancel" hx-target="#plan" hx-vals=''%s'' hx-confirm="Cancel this lunch for everyone?">Cancel lunch</button>', vals)
      else format('<button class="outline small" data-variant="danger" hx-post="/rpc/lunch_leave" hx-vals=''%s'' hx-confirm="Leave this lunch?">Leave this lunch</button>', vals)
    end);
end $$;
