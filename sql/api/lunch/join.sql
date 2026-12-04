-- POST /rpc/lunch_join  Join a plan from its link.

create or replace function api.lunch_join(code text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    t  record;
    me bigint := internal.uid();
begin
    select * into t from internal.plan_teaser(lunch_join.code);

    if not found then
        return internal.reject('That lunch doesn''t exist.');
    elsif t.status = 'cancelled' then
        return internal.reject('This lunch was cancelled.');
    end if;

    if not internal.in_plan(t.id) then
        perform internal.emit(
            e_stream => 'lunch:' || t.id,
            e_type => 'ParticipantJoined',
            e_payload => jsonb_build_object(
                'user_id', me,
                'start_building_id', (select u.home_building_id from data.users u where u.id = me)
            )
        );
    end if;

    perform internal.redirect('/lunch/' || lunch_join.code);
    
    return '';
end $$;
