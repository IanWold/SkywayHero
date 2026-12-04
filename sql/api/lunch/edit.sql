-- GET /rpc/lunch_edit?code=<code>  The plan's header with its details in a form,
-- swapped in by the pencil beside the title. Save posts to lunch_update.

create or replace function api.lunch_edit(code text) returns api."text/html"
language plpgsql stable as $$
declare
    p data.lunch_plans := internal.my_plan(code);
begin
    if p.id is null then
        return internal.reject('You''re not part of this lunch.');
    elsif p.status = 'cancelled' then
        return internal.reject('This lunch was cancelled.');
    end if;
    
    return internal.plan_head(p, true);
end $$;
