-- Lunch plans: who can see a plan, where the group should eat, and the checks
-- the commands share. Commands (sql/api/lunch/) are security definer: they check
-- the caller against the plan, append events, and return the refreshed plan
-- fragment from the primary ("render on write").

-- Used by row-level security on the lunch tables. Security definer so the
-- policy on lunch_participants doesn't recurse into itself.
create or replace function internal.in_plan(pid bigint) returns boolean
language sql stable security definer set search_path = '' as $$
    select exists (
        select 1
        from data.lunch_participants lp
        where lp.plan_id = pid and lp.user_id = internal.uid()
    )
$$;

-- The plan behind a share code, only if the caller takes part (null row otherwise).
create or replace function internal.my_plan(plan_code text) returns data.lunch_plans
language sql stable security definer set search_path = '' as $$
    select p.*
    from data.lunch_plans p
    where p.code = plan_code
        and exists (
            select 1
            from data.lunch_participants lp
            where lp.plan_id = p.id and lp.user_id = internal.uid()
        )
$$;

-- What someone holding the link sees before joining.
create or replace function internal.plan_teaser(plan_code text)
returns table (id bigint, title text, lunch_at timestamptz, status text, organizer text, people int)
language sql stable security definer set search_path = '' as $$
    select
        p.id,
        p.title,
        p.lunch_at,
        p.status,
        u.display_name,
        (select count(*)::int from data.lunch_participants lp where lp.plan_id = p.id)
    from data.lunch_plans p
        join data.users u on u.id = p.owner_id
    where p.code = plan_code
$$;

-- Restaurants and cafes every participant (who has set a starting building) can reach at
-- lunch time within the plan's walking limit. "Fair" = the longest walk anyone
-- has; total is the tie breaker.
create or replace function internal.lunch_suggestions(pid bigint)
returns table (business_id bigint, max_seconds int, total_seconds int)
language sql stable as $$
    with plan as (
        select p.lunch_at, p.max_walk_minutes * 60 as max_s
        from data.lunch_plans p
        where p.id = pid
    ),

    starts as (
        select lp.start_building_id as b, count(*)::int as people
        from data.lunch_participants lp
        where lp.plan_id = pid and lp.start_building_id is not null
        group by lp.start_building_id
    ),

    reach as (
        select
            w.node_id as building_id,
            max(w.seconds) as max_s,
            sum(w.seconds * s.people) as total_s,
            sum(s.people) as people
        from starts s, plan, lateral internal.walk_times(s.b, plan.lunch_at) w
        group by w.node_id
    )

    select b.id, r.max_s::int, r.total_s::int
    from reach r
        join data.live_businesses b on b.building_id = r.building_id
        join data.categories c on c.id = b.category_id and c.kind in ('restaurants', 'cafes')
        cross join plan
    where r.people = (select coalesce(sum(people), 0) from starts) and r.max_s <= plan.max_s
$$;

-- Checks shared by the commands. Returns an error message, or null when allowed.
create or replace function internal.lunch_guard(p data.lunch_plans, need_owner boolean, need_open boolean) returns text
language sql stable as $$
    select case
        when p.id is null then 'You''re not part of this lunch.'
        when need_owner and p.owner_id is distinct from internal.uid() then 'Only the organizer can do that.'
        when need_open and p.status = 'cancelled' then 'This lunch was cancelled.'
        when need_open and p.status = 'decided' then 'This lunch is already decided. The organizer can reopen voting.'
    end
$$;
