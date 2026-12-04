-- POST /rpc/suggestion_apply  Admin applies a suggested edit: removes the review,
-- closes the place, or closes or reopens the skyway (internal.suggestion_change).

create or replace function api.suggestion_apply(id bigint) returns api."text/html"
language plpgsql as $$
declare
    s data.suggestions;
begin
    select * into s from data.suggestions x where x.id = suggestion_apply.id and x.status = 'open' for update;
    
    if not found then
        return internal.reject('Nothing to apply (or you are not an admin).');
    elsif internal.suggestion_change(s) is null then
        return internal.reject('This one needs changing by hand. Make the change, then mark it done.');
    end if;

    if s.problem = 'review' then
        update data.reviews r
        set deleted_at = now()
        where r.id = s.review_id and r.deleted_at is null;
    elsif s.business_id is not null then
        update data.businesses b
        set deleted_at = now(), version = b.version + 1
        where b.id = s.business_id and b.deleted_at is null;
    else
        update data.skyway_links l
        set closed_until = case when s.problem = 'closed' then coalesce(s.closed_until, 'infinity') end
        where l.id in (
            select unnest(n.link_ids) from internal.neighbours(s.building_id) n where n.building_id = s.to_building_id
        );
    end if;

    update data.suggestions x
    set status = 'applied', resolved_by = internal.uid(), resolved_at = now()
    where x.id = s.id;

    perform internal.flash('Applied.');

    return internal.suggestion_queue();
end $$;
