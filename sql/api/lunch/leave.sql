-- POST /rpc/lunch_leave  Leave a plan.

create or replace function api.lunch_leave(code text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_leave.code);
    err text := internal.lunch_guard(p, false, false);
begin
    if err is not null then
        return internal.reject(err);
    elsif p.owner_id = internal.uid() then
        return internal.reject('You''re the organizer. Cancel the lunch instead.');
    end if;

    perform internal.emit('lunch:' || p.id, 'ParticipantLeft', jsonb_build_object('user_id', internal.uid()));
    perform internal.redirect('/lunch');
    
    return '';
end $$;
