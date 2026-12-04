-- POST /rpc/suggestion_reject  Admin rejects a suggested edit: nothing changes.

create or replace function api.suggestion_reject(id bigint) returns api."text/html"
language plpgsql as $$
begin
    update data.suggestions s
        set status = 'rejected', resolved_by = internal.uid(), resolved_at = now()
        where s.id = suggestion_reject.id and s.status = 'open';

    if not found then
        return internal.reject('Nothing to reject (or you are not an admin).');
    end if;

    perform internal.flash('Rejected.');

    return internal.suggestion_queue();
end $$;
