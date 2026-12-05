-- POST /rpc/lunch_create  Start a lunch plan.

-- choose_by is how the plan picks its place: everyone votes ('votes'), SkywayHero picks
-- what suits everyone best ('skywayhero'), or the organizer picks it here ('organizer',
-- with business_id), and the plan starts out decided.
create or replace function api.lunch_create(
    title text,
    day date,
    lunch_time time,
    max_walk int,
    request_key uuid,
    choose_by text default 'votes',
    business_id text default ''
)
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    me    bigint := internal.uid();
    place bigint := nullif(lunch_create.business_id, '')::bigint;
    pid   bigint;
    c     text;
    prior text;
begin
    -- Checked before the request key is kept, so a form that's fixed can be sent again.
    if trim(lunch_create.title) = '' or length(lunch_create.title) > 80 then
        return internal.reject('Give the lunch a title (up to 80 characters).');
    elsif lunch_create.max_walk not between 1 and 30 then
        return internal.reject('Pick a walking limit between 1 and 30 minutes.');
    elsif lunch_create.choose_by not in ('organizer', 'votes', 'skywayhero') then
        return internal.reject('Choose who picks the place.');
    elsif lunch_create.choose_by = 'organizer' and not exists (
        select 1
        from data.live_businesses b
            join data.categories cat on cat.id = b.category_id
        where b.id = place and cat.kind in ('restaurants', 'cafes')
    ) then
        return internal.reject('Pick a place, or let everyone vote.');
    end if;

    -- Idempotent: a double submit finds the key and goes to the plan the first one made.
    insert into data.request_keys (key, user_id) values (lunch_create.request_key, me)
        on conflict (key) do nothing;

    if not found then
        select rk.result into prior from data.request_keys rk where rk.key = lunch_create.request_key;

        perform internal.redirect(coalesce(prior, '/lunch'));

        return '';
    end if;

    pid := nextval('data.lunch_plan_ids');
    c := internal.random_code(8);

    perform internal.emit(
        e_stream => 'lunch:' || pid,
        e_type => 'PlanCreated',
        e_payload => jsonb_build_object(
            'code', c,
            'title', trim(lunch_create.title),
            'owner_id', me,
            'lunch_at', (lunch_create.day + lunch_create.lunch_time) at time zone 'America/Chicago',
            'max_walk_minutes', lunch_create.max_walk,
            'choose_by', lunch_create.choose_by
        )
    );

    perform internal.emit(
        e_stream => 'lunch:' || pid,
        e_type => 'ParticipantJoined',
        e_payload => jsonb_build_object(
            'user_id', me,
            'start_building_id', (select u.home_building_id from data.users u where u.id = me)
        )
    );

    if lunch_create.choose_by = 'organizer' then
        perform internal.emit('lunch:' || pid, 'PlanDecided', jsonb_build_object('business_id', place));
    end if;

    update data.request_keys set result = '/lunch/' || c where key = lunch_create.request_key;

    perform internal.redirect('/lunch/' || c);

    return '';
end $$;
