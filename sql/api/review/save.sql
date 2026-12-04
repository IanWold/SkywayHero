-- POST /rpc/review_save  Add or update your review of a place.

-- Runs as the caller: row-level security makes sure you only write your own.
create or replace function api.review_save(business_id bigint, rating int, body text default '')
returns api."text/html"
language plpgsql as $$
declare
    me bigint := internal.uid();
begin
    if not exists (select 1 from data.live_businesses b where b.id = review_save.business_id) then
        return internal.reject('That place is no longer listed.');
    end if;

    update data.reviews r
    set
        rating = review_save.rating,
        body = nullif(trim(review_save.body), ''),
        updated_at = now()
    where r.business_id = review_save.business_id and r.user_id = me and r.deleted_at is null;
    if not found then
        insert into data.reviews (business_id, user_id, rating, body)
        values (review_save.business_id, me, review_save.rating, nullif(trim(review_save.body), ''));
    end if;

    perform internal.flash('Review saved. Thanks!');
    return internal.reviews_section(review_save.business_id);
end $$;
