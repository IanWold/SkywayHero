-- POST /rpc/suggestion_done  Admin marks a suggested edit done, having made the
-- change by hand.

create or replace function api.suggestion_done(id bigint) returns api."text/html"
language plpgsql as $$
begin
    update data.suggestions s
        set status = 'done', resolved_by = internal.uid(), resolved_at = now()
        where s.id = suggestion_done.id and s.status = 'open';
    
    if not found then
        return internal.reject('Nothing to mark done (or you are not an admin).');
    end if;

    perform internal.flash('Marked done.');

    return internal.suggestion_queue();
end $$;
