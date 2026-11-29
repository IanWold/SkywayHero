-- Lunch plan pieces.

create or replace function internal.status_badge(status text) returns text
language sql immutable as $$
  select case status when 'open' then '<span class="badge" data-variant="success">Voting</span>'
                     when 'decided' then '<span class="badge">Decided</span>'
                     else '<span class="badge" data-variant="danger">Cancelled</span>' end
$$;

create or replace function internal.walk_options(selected int) returns text
language sql immutable as $$
  select string_agg(format('<option value="%1$s"%2$s>%1$s min</option>', m,
                           case when m = selected then ' selected' else '' end), '' order by m)
    from unnest(array[3, 5, 10, 15, 20, 30]) m
$$;

create or replace function internal.describe_event(e data.events) returns text
language sql stable as $$
  select format('<li><small><time datetime="%s" class="text-light">%s</time> %s</small></li>',
    to_char(e.at, 'YYYY-MM-DD"T"HH24:MI:SSOF'),
    to_char(e.at at time zone 'America/Chicago', 'Dy FMHH12:MI AM'),
    case e.type
      when 'PlanCreated'       then format('%s started planning', who)
      when 'PlanUpdated'       then format('%s changed the details', who)
      when 'ParticipantJoined' then format('%s joined', subject)
      when 'ParticipantLeft'   then format('%s left', subject)
      when 'ParticipantMoved'  then case when building is null then format('%s cleared their starting building', subject)
                                         else format('%s is starting from %s', subject, building) end
      when 'VoteCast'          then format('%s voted for %s', subject, place)
      when 'VoteWithdrawn'     then format('%s took back their vote for %s', subject, place)
      when 'PlanDecided'       then format('%s picked <strong>%s</strong>', who, place)
      when 'PlanReopened'      then format('%s reopened voting', who)
      when 'PlanCancelled'     then format('%s cancelled the lunch', who)
      when 'InviteSent'        then format('%s invited %s', who, internal.h(e.payload ->> 'email'))
      else internal.h(e.type)
    end)
  from (select
          coalesce((select internal.h(u.display_name) from data.users u where u.id = e.actor::bigint), 'Someone') as who,
          (select internal.h(u.display_name) from data.users u where u.id = (e.payload ->> 'user_id')::bigint) as subject,
          (select internal.h(b.name) from data.businesses b where b.id = (e.payload ->> 'business_id')::bigint) as place,
          (select internal.h(b.name) from data.buildings b where b.id = (e.payload ->> 'start_building_id')::bigint) as building
       ) x
$$;

-- A plan in your list of lunches: title, when (and where, once decided), who's
-- coming and its status.
create or replace function internal.plan_row(p data.lunch_plans) returns text
language sql stable as $$
  select format('<li class="hstack justify-between"><span class="vstack gap-1"><a href="/lunch/%s"><strong>%s</strong></a>'
                '<small class="text-light">%s%s</small></span><span class="hstack gap-2">%s%s</span></li>',
    p.code, internal.h(p.title), internal.fmt_when(p.lunch_at),
    coalesce((select ' · ' || internal.h(b.name) from data.businesses b where b.id = p.decided_business_id), ''),
    internal.avatars(people.names, format('%s %s: %s', cardinality(people.names),
                                          case when cardinality(people.names) = 1 then 'person' else 'people' end,
                                          internal.and_list(people.names))),
    internal.status_badge(p.status))
  from (select array_agg(u.display_name order by lp.joined_at) as names
          from data.lunch_participants lp
          join data.users u on u.id = lp.user_id
         where lp.plan_id = p.id) people
$$;

-- When a plan is, the walking limit and who organized it.
create or replace function internal.plan_meta(p data.lunch_plans) returns text
language sql stable as $$
  select format('<p class="text-light">%s · walk up to %s min · organized by %s</p>',
    internal.fmt_when(p.lunch_at), p.max_walk_minutes,
    (select internal.h(u.display_name) from data.users u where u.id = p.owner_id))
$$;

-- The top of a plan: its status, title and details, and the invite link. Anyone
-- who has joined can edit the details, until the lunch is cancelled: the pencil
-- swaps this header for the same header with a form in it (api.lunch_edit), and
-- Save (api.lunch_update) or Cancel brings back the whole plan.
create or replace function internal.plan_head(p data.lunch_plans, editing boolean default false) returns text
language sql stable as $$
  select format($html$
<header class="mb-6">
  <p class="hstack gap-2 mb-2"><small class="text-light">Lunch plan</small> %1$s</p>
  %2$s
  <p class="hstack gap-2%3$s"><small class="text-light">Invite link</small> <code>/lunch/%4$s</code>
    <button class="outline small" data-copy-path="/lunch/%4$s">Copy</button></p>
</header>$html$,
    internal.status_badge(p.status),
    case
      when editing then format($f$<form class="plan-edit" hx-post="/rpc/lunch_update" hx-target="#plan">
    <input type="hidden" name="code" value="%1$s">
    <input type="hidden" name="version" value="%2$s">
    <input name="title" value="%3$s" required maxlength="80" aria-label="Title" class="mb-4">
    <div class="row">
      <label data-field class="col-3">Day <input type="date" name="day" value="%4$s" required></label>
      <label data-field class="col-3">Time <input type="time" name="lunch_time" value="%5$s" step="300" required></label>
      <label data-field class="col-3">Walk at most <select name="max_walk">%6$s</select></label>
    </div>
    <div class="hstack">
      <button type="submit">Save</button>
      <button type="button" class="outline" hx-get="/rpc/lunch_body?code=%1$s" hx-target="#plan">Cancel</button>
    </div>
  </form>$f$,
        p.code, p.version, internal.h(p.title),
        (p.lunch_at at time zone 'America/Chicago')::date,
        to_char(p.lunch_at at time zone 'America/Chicago', 'HH24:MI'),
        internal.walk_options(p.max_walk_minutes))
      when p.status = 'cancelled' then format('<h1 class="mt-2">%s</h1>
  %s', internal.h(p.title), internal.plan_meta(p))
      else format('<div class="hstack gap-2 mt-2 mb-6"><h1>%s</h1><button class="ghost icon" hx-get="/rpc/lunch_edit?code=%s" '
                  'hx-target="closest header" hx-swap="outerHTML" aria-label="Edit details" data-tooltip="Edit details">%s</button></div>
  %s', internal.h(p.title), p.code, internal.icon('edit'), internal.plan_meta(p))
    end,
    case when editing then ' mt-6' else '' end,
    p.code)
$$;
