-- POST /rpc/lunch_create  Start a lunch plan.

create or replace function api.lunch_create(title text, day date, lunch_time time, max_walk int, request_key uuid)
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    me    bigint := internal.uid();
    pid   bigint;
    c     text;
    prior text;
begin
    -- Idempotent: a double submit finds the key and goes to the plan the first one made.
    insert into data.request_keys (key, user_id) values (lunch_create.request_key, me)
        on conflict (key) do nothing;

    if not found then
        select rk.result into prior from data.request_keys rk where rk.key = lunch_create.request_key;

        perform internal.redirect(coalesce(prior, '/lunch'));
        
        return '';
    end if;

    if trim(lunch_create.title) = '' or length(lunch_create.title) > 80 then
        return internal.reject('Give the lunch a title (up to 80 characters).');
    elsif lunch_create.max_walk not between 1 and 30 then
        return internal.reject('Pick a walking limit between 1 and 30 minutes.');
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
            'max_walk_minutes', lunch_create.max_walk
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

    update data.request_keys set result = '/lunch/' || c where key = lunch_create.request_key;

    perform internal.redirect('/lunch/' || c);

    return '';
end $$;
