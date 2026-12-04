-- POST /rpc/review_delete  Soft-delete your review.

-- Soft delete: web roles have no DELETE grant; this is the only way to delete.
create or replace function api.review_delete(id bigint) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    bid bigint;
begin
    update data.reviews r
    set deleted_at = now()
    where r.id = review_delete.id and r.user_id = internal.uid() and r.deleted_at is null
    returning r.business_id into bid;
    if bid is null then
        return internal.reject('Nothing to delete.');
    end if;
    perform internal.flash('Review deleted.');
    return internal.reviews_section(bid);
end $$;
