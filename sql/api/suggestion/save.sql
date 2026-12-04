-- POST /rpc/suggestion_save  Send a suggested edit to the admins' queue.

-- Runs as the caller: row-level security makes sure it's sent in your name.
create or replace function api.suggestion_save(
    place text default '',
    building text default '',
    to_building text default '',
    review text default '',
    problem text default '',
    closed_until text default '',
    note text default ''
)
returns api."text/html"
language plpgsql as $$
declare
    t       record;
    reopens date := nullif(suggestion_save.closed_until, '')::date;
begin
    t := internal.suggestion_target(place, building, to_building, review);
    if t.kind is null then
        return internal.alert('We couldn''t find what this is about. It may have been removed.');
    elsif not exists (
        select 1
        from internal.suggestion_problems(t.kind, t.skyway_closed_until is not null) p
        where p.problem = suggestion_save.problem
    ) then
        return internal.alert('Choose what''s wrong.');
    elsif t.kind = 'skyway'
        and suggestion_save.problem = 'closed'
        and reopens <= (now() at time zone 'America/Chicago')::date
    then
        return internal.alert('The day it reopens has to be after today.');
    end if;

    insert into data.suggestions (
        user_id,
        business_id,
        building_id,
        to_building_id,
        review_id,
        problem,
        closed_until,
        note
    )
    values (
        internal.uid(),
        t.business_id,
        t.building_id,
        t.to_building_id,
        t.review_id,
        suggestion_save.problem,
        case when t.kind = 'skyway' and suggestion_save.problem = 'closed' then reopens end,
        nullif(trim(suggestion_save.note), '')
    );

    perform internal.add_header('HX-Retarget', '#suggest');
    return internal.tpl(
        template => $html$
<h1>Thanks!</h1>
<p>An admin will take a look and put it right.</p>
<p><a class="button outline" href="{{back_href}}">Back to {{back_name}}</a></p>$html$,

        vals => jsonb_build_object('back_href', t.back_href, 'back_name', t.back_name)
    );
end $$;
