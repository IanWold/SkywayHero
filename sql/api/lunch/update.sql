-- POST /rpc/lunch_update  Change the title, time or walking limit.

-- Optimistic concurrency: the form carries the version it was rendered from.
create or replace function api.lunch_update(code text, version int, title text, day date, lunch_time time, max_walk int)
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_update.code);
    err text := internal.lunch_guard(p, false, false);
begin
    if err is not null then
        return internal.reject(err);
    elsif p.version <> lunch_update.version then
        perform internal.flash(
            message => 'Someone changed the details while you were editing. Here is the latest; try again.',
            kind => 'warn'
        );
        return api.lunch_body(lunch_update.code);
    elsif trim(lunch_update.title) = '' or length(lunch_update.title) > 80 then
        return internal.reject('Give the lunch a title (up to 80 characters).');
    elsif lunch_update.max_walk not between 1 and 30 then
        return internal.reject('Pick a walking limit between 1 and 30 minutes.');
    end if;

    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type => 'PlanUpdated',
        e_payload => jsonb_build_object(
            'title', trim(lunch_update.title),
            'lunch_at', (lunch_update.day + lunch_update.lunch_time) at time zone 'America/Chicago',
            'max_walk_minutes', lunch_update.max_walk
        )
    );

    perform internal.flash('Details saved.');
    
    return api.lunch_body(lunch_update.code);
end $$;
