-- GET /rpc/lunch_body?code=<code>  The live part of a plan; refetched on SSE events.

-- The live part of the plan page: its header, then where to go (or where we're
-- going) beside who's coming and what has happened. The queries are here; the
-- pieces they fill are components in sql/components/lunch.sql. Where to? lists the
-- places in SkywayHero's order (internal.lunch_suggestions); the place deciding now
-- would pick is the one with the most votes when the plan takes votes (a tie goes to
-- the one higher on the list), and otherwise the top one.
create or replace function api.lunch_body(code text) returns api."text/html"
language plpgsql stable as $$
declare
    p          data.lunch_plans := internal.my_plan(code);
    me         bigint := internal.uid();
    is_owner   boolean;
    n_people   int;
    n_started  int;
    people     text;
    missing    text[];
    invited    text[];
    dest       record;
    items      text;
    leader_id  bigint;
    leader     text;
    top_suits  int;
    main       text;
    activity   text;
begin
    if p.id is null then
        return '<p class="text-light">You''re not part of this lunch.</p>';
    end if;

    is_owner := p.owner_id = me;

    -- Who's coming, and who hasn't set where they start
    select
        count(*)::int,
        count(lp.start_building_id)::int,
        string_agg(
            internal.participant_row(
                plan_code => p.code,
                name => u.username,
                is_me => lp.user_id = me,
                is_organizer => lp.user_id = p.owner_id,
                start_building_id => lp.start_building_id,
                start_building => bl.name,
                cuisine_id => lp.cuisine_id,
                budget => lp.budget,
                ask_preferences => p.status = 'open'
            ),
            ''
            order by lp.joined_at
        ),
        array_agg(u.username order by lp.joined_at) filter (where lp.start_building_id is null)
        into n_people, n_started, people, missing
        from data.lunch_participants lp
            join data.users u on u.id = lp.user_id
            left join data.buildings bl on bl.id = lp.start_building_id
        where lp.plan_id = p.id;

    select array_agg(coalesce(u.username, i.email) order by i.at) into invited
        from data.lunch_invites i
            left join data.users u on u.id = i.user_id
        where i.plan_id = p.id;

    if p.status = 'open' then
        with s as (
            select * from internal.lunch_suggestions(p.id)
        ),

        v as (
            select
                lv.business_id,
                count(*)::int as n,
                array_agg(u.username order by lv.at) as names,
                bool_or(lv.user_id = me) as mine
            from data.lunch_votes lv
                join data.users u on u.id = lv.user_id
            where lv.plan_id = p.id
            group by lv.business_id
        ),

        c as (
            select
                coalesce(s.business_id, v.business_id) as bid,
                s.max_seconds,
                s.rank,
                s.suits,
                s.missing_diets,
                s.over_budget,
                s.other_cuisine,
                coalesce(v.n, 0) as votes,
                v.names,
                coalesce(v.mine, false) as mine
            from s
                full join v on v.business_id = s.business_id
        ),

        ranked as (
            select
                c.*,
                b.slug,
                b.name,
                b.price,
                cat.name as cat,
                bl.name as bname,
                r.avg_rating,
                row_number() over (order by c.rank nulls last, b.name) as ord,
                row_number() over (order by case when p.choose_by = 'votes' then c.votes end desc nulls last, c.rank nulls last, b.name) as lead
            from c
                join data.live_businesses b on b.id = c.bid
                join data.categories cat on cat.id = b.category_id
                join data.buildings bl on bl.id = b.building_id
                left join data.business_ratings r on r.business_id = b.id
        )

        select
            string_agg(
                internal.suggestion_row(
                    plan_code => p.code,
                    business_id => r.bid,
                    slug => r.slug,
                    name => r.name,
                    category => r.cat,
                    price => r.price,
                    building => r.bname,
                    max_seconds => r.max_seconds,
                    avg_rating => r.avg_rating,
                    rank => r.rank,
                    missing_diets => r.missing_diets,
                    over_budget => r.over_budget,
                    other_cuisine => r.other_cuisine,
                    voters => r.names,
                    mine => r.mine,
                    can_vote => p.choose_by = 'votes',
                    can_pick => p.choose_by = 'organizer' and is_owner
                ),
                ''
                order by r.ord
            ),
            min(r.bid) filter (where r.lead = 1),
            min(r.name) filter (where r.lead = 1),
            min(r.suits) filter (where r.rank = 1)
        into items, leader_id, leader, top_suits
        from ranked r;

        main := internal.where_to_card(
            plan_code => p.code,
            choose_by => p.choose_by,
            max_walk => p.max_walk_minutes,
            items_html => items,
            n_started => n_started,
            suits_everyone => coalesce(top_suits >= n_people, true),
            needs => internal.plan_needs(p.id),
            leader_id => leader_id,
            leader => leader,
            can_decide => is_owner
        );
    elsif p.status = 'decided' then
        select b.slug, b.name, c.name as category, b.building_id, bl.slug as building_slug, bl.name as building
            into dest
            from data.businesses b
                join data.categories c on c.id = b.category_id
                join data.buildings bl on bl.id = b.building_id
            where b.id = p.decided_business_id;

        select string_agg(
            internal.walk_there_row(
                name => u.username,
                start_slug => sb.slug,
                start_building => sb.name,
                dest_slug => dest.building_slug,
                seconds => w.seconds
            ),
            ''
            order by lp.joined_at
        )
            into items
            from data.lunch_participants lp
                join data.users u on u.id = lp.user_id
                left join data.buildings sb on sb.id = lp.start_building_id
                left join lateral (
                    select tw.seconds
                    from internal.walk_times(lp.start_building_id, p.lunch_at) tw
                    where tw.node_id = dest.building_id
                ) w on true
            where lp.plan_id = p.id;

        main := internal.decision_card(
            plan_code => p.code,
            choose_by => p.choose_by,
            can_reopen => is_owner,
            slug => dest.slug,
            name => dest.name,
            category => dest.category,
            building_slug => dest.building_slug,
            building => dest.building,
            walks_html => items
        );
    else
        main := '<section class="card"><p class="text-light">This lunch was cancelled.</p></section>';
    end if;

    -- What has happened, newest first. What someone is in the mood for, and their
    -- budget, are their own business.
    select string_agg(x.html, '' order by x.id desc)
        into activity
        from (
            select e.id, internal.describe_event(e) as html
            from data.events e
            where e.stream = 'lunch:' || p.id and e.type <> 'ParticipantPreferencesSet'
            order by e.id desc
            limit 25
        ) x;

    return internal.plan_head(p) || internal.tpl(
        template => $html$
<div class="row">
    <div class="col-7 vstack gap-4">
        {{{main}}}
    </div>
    <div class="col-5 vstack gap-4">
        {{{whos_coming}}}
        <section class="card">
            <h2>Activity</h2>
            <ul class="unstyled vstack gap-2 activity">{{{activity}}}</ul>
        </section>
        <p class="align-right">{{{cancel_or_leave}}}</p>
    </div>
</div>$html$,

        vals => jsonb_build_object(
            'main', main,
            'whos_coming', internal.whos_coming_card(
                plan_code => p.code,
                n_people => n_people,
                people_html => people,
                missing => missing,
                invited => invited
            ),
            'activity', activity,
            'cancel_or_leave',
                case when p.status <> 'cancelled'
                    then internal.cancel_or_leave_button(p.code, is_owner)
                    else ''
                end
        )
    );
end $$;
