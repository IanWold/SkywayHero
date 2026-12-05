-- POST /rpc/lunch_vote  Vote for a place, or take the vote back.

create or replace function api.lunch_vote(code text, business_id bigint) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p   data.lunch_plans := internal.my_plan(lunch_vote.code);
    err text := internal.lunch_guard(p, false, true);
begin
    if err is not null then
        return internal.reject(err);
    elsif p.choose_by <> 'votes' then
        return internal.reject('This lunch doesn''t take votes.');
    elsif not exists (select 1 from data.live_businesses b where b.id = lunch_vote.business_id) then
        return internal.reject('That place is no longer listed.');
    end if;

    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type =>
            case when exists (
                select 1
                from data.lunch_votes v
                where v.plan_id = p.id and v.user_id = internal.uid() and v.business_id = lunch_vote.business_id
            )
                then 'VoteWithdrawn'
                else 'VoteCast'
            end,
        e_payload => jsonb_build_object('user_id', internal.uid(), 'business_id', lunch_vote.business_id)
    );

    return api.lunch_body(lunch_vote.code);
end $$;
