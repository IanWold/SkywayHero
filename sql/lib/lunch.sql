-- Lunch plans: who can see a plan, where the group should eat, and the checks
-- the commands share. Commands (sql/api/lunch/) are security definer: they check
-- the caller against the plan, append events, and return the refreshed plan
-- fragment from the primary ("render on write").

-- The dietary needs someone can set on their account, and the options a place can list,
-- in the order forms show them. The migrations' check constraints repeat the slugs,
-- which are also the forms' field names: PostgREST keeps only the last value of a form
-- field sent more than once, so each checkbox has a name of its own.
create or replace function internal.diets() returns table (ord int, slug text, label text)
language sql immutable as $$
    values
        (1, 'vegetarian', 'Vegetarian'),
        (2, 'vegan', 'Vegan'),
        (3, 'gluten_free', 'Gluten-free'),
        (4, 'halal', 'Halal'),
        (5, 'kosher', 'Kosher')
$$;

-- The checkboxes a form sent, as a list of diets.
create or replace function internal.diet_list(vegetarian text, vegan text, gluten_free text, halal text, kosher text)
returns text[]
language sql immutable as $$
    select array_remove(
        array[
            case when vegetarian <> '' then 'vegetarian' end,
            case when vegan <> '' then 'vegan' end,
            case when gluten_free <> '' then 'gluten_free' end,
            case when halal <> '' then 'halal' end,
            case when kosher <> '' then 'kosher' end
        ],
        null
    )
$$;

-- Your own dietary needs. The web roles can't read anyone's (they're private), so this
-- reads them as the owner.
create or replace function internal.my_diets() returns text[]
language sql stable security definer set search_path = '' as $$
    select u.diets from data.users u where u.id = internal.uid()
$$;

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

-- What someone holding the link sees before joining, with the place once it's decided.
create or replace function internal.plan_teaser(plan_code text)
returns table (id bigint, title text, lunch_at timestamptz, status text, organizer text, people int, place text)
language sql stable security definer set search_path = '' as $$
    select
        p.id,
        p.title,
        p.lunch_at,
        p.status,
        u.username,
        (select count(*)::int from data.lunch_participants lp where lp.plan_id = p.id),
        (select b.name from data.businesses b where b.id = p.decided_business_id and p.status = 'decided')
    from data.lunch_plans p
        join data.users u on u.id = p.owner_id
    where p.code = plan_code
$$;

-- The dietary needs anyone in a plan has, in the usual order: what the group needs, never
-- whose needs they are. Empty for someone who isn't in the plan.
create or replace function internal.plan_needs(pid bigint) returns text[]
language sql stable security definer set search_path = '' as $$
    select array(
        select d.slug
        from internal.diets() d
        where internal.in_plan(pid) and exists (
            select 1
            from data.lunch_participants lp
                join data.users u on u.id = lp.user_id
            where lp.plan_id = pid and d.slug = any(u.diets)
        )
        order by d.ord
    )
$$;

-- Diets as words for a sentence: {vegan,gluten_free} is {vegan,gluten-free}.
create or replace function internal.diet_words(slugs text[]) returns text[]
language sql immutable as $$
    select array(select lower(d.label) from internal.diets() d where d.slug = any(slugs) order by d.ord)
$$;

-- Restaurants and cafes everyone who has set where they start can reach at lunch time
-- within the plan's walking limit, best first (rank): the places that list the most
-- people's dietary needs, then those that suit the most people completely (their needs,
-- what they're in the mood for and their budget), then the fairest walk (the longest
-- anyone has; the total breaks ties), then the rating. Everyone in the plan counts
-- towards needs and preferences, even before they've said where they start. A vegan
-- option is a vegetarian one too, and a place without a price fits any budget.
--
-- Dietary needs are private, so this runs as the owner and says only how many people a
-- place suits and which needs it doesn't list, never whose they are.
create or replace function internal.lunch_suggestions(pid bigint)
returns table (
    business_id bigint,
    max_seconds int,
    total_seconds int,
    rank int,
    suits int,
    missing_diets text[],
    over_budget int,
    other_cuisine int
)
language sql stable security definer set search_path = '' as $$
    with plan as (
        select p.lunch_at, p.max_walk_minutes * 60 as max_s
        from data.lunch_plans p
        where p.id = pid and internal.in_plan(pid)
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
    ),

    people as (
        select u.diets, lp.cuisine_id, lp.budget
        from data.lunch_participants lp
            join data.users u on u.id = lp.user_id
        where lp.plan_id = pid
    ),

    places as (
        select
            b.id,
            b.name,
            b.category_id,
            b.price,
            case when 'vegan' = any(b.diets) then b.diets || '{vegetarian}' else b.diets end as diets,
            r.max_s,
            r.total_s
        from reach r
            join data.live_businesses b on b.building_id = r.building_id
            join data.categories c on c.id = b.category_id and c.kind in ('restaurants', 'cafes')
            cross join plan
        where r.people = (select coalesce(sum(people), 0) from starts) and r.max_s <= plan.max_s
    ),

    fit as (
        select
            pl.id,
            count(*) filter (where pe.diets <@ pl.diets) as needs_met,
            count(*) filter (
                where pe.diets <@ pl.diets
                    and (pe.cuisine_id is null or pe.cuisine_id = pl.category_id)
                    and (pe.budget is null or pl.price is null or pl.price <= pe.budget)
            ) as suits,
            count(*) filter (where pl.price > pe.budget) as over_budget,
            count(*) filter (where pe.cuisine_id <> pl.category_id) as other_cuisine
        from places pl
            cross join people pe
        group by pl.id
    )

    select
        pl.id,
        pl.max_s::int,
        pl.total_s::int,
        row_number() over (order by f.needs_met desc, f.suits desc, pl.max_s, pl.total_s, r.avg_rating desc nulls last, pl.name)::int,
        f.suits::int,
        array(
            select d.slug
            from internal.diets() d
            where d.slug <> all(pl.diets) and exists (select 1 from people pe where d.slug = any(pe.diets))
            order by d.ord
        ),
        f.over_budget::int,
        f.other_cuisine::int
    from places pl
        join fit f on f.id = pl.id
        left join data.business_ratings r on r.business_id = pl.id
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
