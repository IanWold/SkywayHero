-- POST /rpc/lunch_reopen  The organizer reopens voting.

create or replace function api.lunch_reopen(code text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_reopen.code);
    err text := internal.lunch_guard(p, true, false);
begin
    if err is not null then
        return internal.reject(err);
    elsif p.status <> 'decided' then
        return internal.reject('Voting is already open.');
    end if;

    perform internal.emit('lunch:' || p.id, 'PlanReopened', '{}');
    
    return api.lunch_body(lunch_reopen.code);
end $$;
