-- POST /rpc/lunch_set_preferences  Say what you're in the mood for, and the most you want
-- to spend. Both are optional; the others in the plan never see them.

create or replace function api.lunch_set_preferences(code text, cuisine text default '', budget text default '')
returns api."text/html"
language plpgsql security definer set search_path = '' as $fn$
declare
    p    data.lunch_plans := internal.my_plan(lunch_set_preferences.code);
    err  text := internal.lunch_guard(p, false, false);
    food bigint := nullif(lunch_set_preferences.cuisine, '')::bigint;
    most smallint := nullif(lunch_set_preferences.budget, '')::smallint;
begin
    if err is not null then
        return internal.reject(err);
    elsif food is not null and not exists (
        select 1
        from data.categories c
        where c.id = food and c.kind in ('restaurants', 'cafes')
    ) then
        return internal.reject('Pick one of the kinds of food.');
    elsif most not between 1 and 3 then
        return internal.reject('Pick a budget from $ to $$$.');
    end if;

    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type => 'ParticipantPreferencesSet',
        e_payload => jsonb_build_object('user_id', internal.uid(), 'cuisine_id', food, 'budget', most)
    );

    return api.lunch_body(lunch_set_preferences.code);
end $fn$;
