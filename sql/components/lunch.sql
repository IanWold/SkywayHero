-- Lunch plan pieces.

create or replace function internal.status_badge(status text) returns text
language sql immutable as $$
  select format('<span class="badge status-%s">%s</span>', status,
                case status when 'open' then 'Voting' when 'decided' then 'Decided' else 'Cancelled' end)
$$;

create or replace function internal.walk_options(selected int) returns text
language sql immutable as $$
  select string_agg(format('<option value="%1$s"%2$s>%1$s min</option>', m,
                           case when m = selected then ' selected' else '' end), '' order by m)
    from unnest(array[3, 5, 10, 15, 20, 30]) m
$$;

create or replace function internal.describe_event(e data.events) returns text
language sql stable as $$
  select format('<li><time datetime="%s">%s</time> %s</li>',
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

create or replace function internal.plan_row(p data.lunch_plans) returns text
language sql stable as $$
  select format('<li><a href="/lunch/%s">%s</a><span class="muted">%s</span><span class="end">%s<span class="muted">%s %s</span>%s</span></li>',
    p.code, internal.h(p.title), internal.fmt_when(p.lunch_at), internal.status_badge(p.status),
    (select count(*) from data.lunch_participants lp where lp.plan_id = p.id),
    case when (select count(*) from data.lunch_participants lp where lp.plan_id = p.id) = 1 then 'person' else 'people' end,
    coalesce((select format('<span>%s</span>', internal.h(b.name)) from data.businesses b
               where b.id = p.decided_business_id), ''))
$$;
