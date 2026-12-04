-- POST /rpc/lunch_cancel  The organizer cancels the lunch.

create or replace function api.lunch_cancel(code text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_cancel.code);
    err text := internal.lunch_guard(p, true, false);
begin
    if err is not null then
        return internal.reject(err);
    end if;

    perform internal.emit('lunch:' || p.id, 'PlanCancelled', '{}');
    
    return api.lunch_body(lunch_cancel.code);
end $$;
