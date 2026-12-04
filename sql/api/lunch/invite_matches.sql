-- GET /rpc/lunch_invite_matches?code=<code>&invitee=<typed>  The usernames that start with
-- what's typed in the invite box, for the list under it: the people you've had lunch with
-- most recently first, then the rest alphabetically. Not anyone already coming or already
-- invited by username, and nothing for an email address (usernames have no @).

create or replace function api.lunch_invite_matches(code text, invitee text default '') returns api."text/html"
language sql stable as $$
    with last_lunch as (
        select lp.user_id, max(shared.lunch_at) as at
        from data.lunch_plans shared
            join data.lunch_participants lp on lp.plan_id = shared.id
        where shared.status <> 'cancelled'
        group by lp.user_id
    ),

    matches as (
        select
            u.username,
            row_number() over (order by l.at desc nulls last, lower(u.username)) as rank
        from internal.my_plan(lunch_invite_matches.code) p
            join data.users u on starts_with(lower(u.username), lower(trim(lunch_invite_matches.invitee)))
            left join last_lunch l on l.user_id = u.id
        where p.id is not null
            and trim(lunch_invite_matches.invitee) <> ''
            and not exists (select 1 from data.lunch_participants lp where lp.plan_id = p.id and lp.user_id = u.id)
            and not exists (select 1 from data.lunch_invites i where i.plan_id = p.id and i.user_id = u.id)
    )

    select internal.invite_suggestions(array_agg(m.username order by m.rank))
    from matches m
    where m.rank <= 6
$$;
