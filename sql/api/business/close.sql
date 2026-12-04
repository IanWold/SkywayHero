-- POST /rpc/business_close  Admin marks a place closed (soft delete).

-- Soft delete: closed places drop out of listings (data.live_businesses) but
-- keep their reviews and lunch history.
create or replace function api.business_close(id bigint) returns api."text/html"
language plpgsql as $$
begin
    update data.businesses b
    set deleted_at = now(), version = b.version + 1
    where b.id = business_close.id and b.deleted_at is null;
    if not found then
        return internal.reject('Nothing to close (or you are not an admin).');
    end if;
    perform internal.redirect('/places');
    return '';
end $$;
