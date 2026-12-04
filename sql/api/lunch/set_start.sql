-- POST /rpc/lunch_set_start  Set the building you're walking from.

create or replace function api.lunch_set_start(code text, building_id text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_set_start.code);
    err text := internal.lunch_guard(p, false, false);
begin
    if err is not null then
        return internal.reject(err);
    end if;

    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type => 'ParticipantMoved',
        e_payload => jsonb_build_object(
            'user_id', internal.uid(),
            'start_building_id', nullif(lunch_set_start.building_id, '')::bigint
        )
    );
    
    return api.lunch_body(lunch_set_start.code);
end $$;
