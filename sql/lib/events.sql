-- The event log behind lunch plans.
--
--   command function (sql/api/lunch/) -> insert into data.events
--     -> row trigger projects the event into data.lunch_* (same transaction)
--     -> statement trigger publishes "changed" to Mercure (sent after commit)
--     -> browsers refetch the plan fragment over SSE
--
-- internal.rebuild_lunch_projections() rebuilds the lunch_* tables from the events.

create or replace function internal.reject_change() returns trigger
language plpgsql as $$
begin
    raise exception '% is append-only', tg_table_name;
end $$;

create or replace trigger events_append_only
    before update or delete on data.events
    for each row execute function internal.reject_change();

create or replace trigger events_no_truncate
    before truncate on data.events
    for each statement execute function internal.reject_change();

-- Append an event as the current user.
create or replace function internal.emit(e_stream text, e_type text, e_payload jsonb) returns void
language sql security definer set search_path = '' as $$
    insert into data.events (stream, type, payload, actor)
    values (e_stream, e_type, e_payload, internal.uid()::text);
$$;

-- Apply one event to the projections. Kept separate from the trigger so
-- the projections can be rebuilt by replaying every event in id order.
create or replace function internal.apply_lunch_event(e data.events) returns void
language plpgsql security definer set search_path = '' as $$
declare
    pid bigint := split_part(e.stream, ':', 2)::bigint;
    who bigint := (e.payload ->> 'user_id')::bigint;
begin
    case e.type
        when 'PlanCreated' then
            -- Plans from before choose_by took votes.
            insert into data.lunch_plans (id, code, title, owner_id, lunch_at, max_walk_minutes, choose_by, created_at)
            values (
                pid,
                e.payload ->> 'code',
                e.payload ->> 'title',
                (e.payload ->> 'owner_id')::bigint,
                (e.payload ->> 'lunch_at')::timestamptz,
                (e.payload ->> 'max_walk_minutes')::smallint,
                coalesce(e.payload ->> 'choose_by', 'votes'),
                e.at
            );
        when 'PlanUpdated' then
            update data.lunch_plans
            set
                title = e.payload ->> 'title',
                lunch_at = (e.payload ->> 'lunch_at')::timestamptz,
                max_walk_minutes = (e.payload ->> 'max_walk_minutes')::smallint,
                version = version + 1
            where id = pid;
        when 'PlanDecided' then
            update data.lunch_plans
            set status = 'decided', decided_business_id = (e.payload ->> 'business_id')::bigint
            where id = pid;
        when 'PlanReopened' then
            update data.lunch_plans set status = 'open', decided_business_id = null where id = pid;
        when 'PlanCancelled' then
            update data.lunch_plans set status = 'cancelled' where id = pid;
        when 'ParticipantJoined' then
            insert into data.lunch_participants (plan_id, user_id, start_building_id, joined_at)
            values (pid, who, (e.payload ->> 'start_building_id')::bigint, e.at)
            on conflict (plan_id, user_id) do nothing;
        when 'ParticipantMoved' then
            update data.lunch_participants
            set start_building_id = (e.payload ->> 'start_building_id')::bigint
            where plan_id = pid and user_id = who;
        when 'ParticipantPreferencesSet' then
            update data.lunch_participants
            set cuisine_id = (e.payload ->> 'cuisine_id')::bigint, budget = (e.payload ->> 'budget')::smallint
            where plan_id = pid and user_id = who;
        when 'ParticipantLeft' then
            delete from data.lunch_votes where plan_id = pid and user_id = who;
            delete from data.lunch_participants where plan_id = pid and user_id = who;
        when 'VoteCast' then
            insert into data.lunch_votes (plan_id, user_id, business_id, at)
            values (pid, who, (e.payload ->> 'business_id')::bigint, e.at)
            on conflict do nothing;
        when 'VoteWithdrawn' then
            delete from data.lunch_votes
            where plan_id = pid and user_id = who and business_id = (e.payload ->> 'business_id')::bigint;
        when 'InviteSent' then
            insert into data.lunch_invites (plan_id, email, user_id, invited_by, at)
            values (pid, e.payload ->> 'email', who, (e.payload ->> 'invited_by')::bigint, e.at)
            on conflict do nothing;
        else
            null;  -- unknown types are kept but not projected
    end case;
end $$;

create or replace function internal.project_event() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if new.stream like 'lunch:%' then
        perform internal.apply_lunch_event(new);
    end if;
    return null;
end $$;

create or replace trigger events_project
    after insert on data.events
    for each row execute function internal.project_event();

-- One Mercure publish per plan touched by the statement (topic "lunch/<id>").
-- Plan ids are not secret: the refetch is still checked against the viewer.
create or replace function internal.events_publish() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
    s text;
begin
    for s in select distinct n.stream from new_events n where n.stream like 'lunch:%' loop
        perform internal.publish(replace(s, ':', '/'), 'changed');
    end loop;
    return null;
end $$;

create or replace trigger events_publish
    after insert on data.events
    referencing new table as new_events
    for each statement execute function internal.events_publish();

create or replace function internal.rebuild_lunch_projections() returns void
language plpgsql security definer set search_path = '' as $$
declare
    e data.events;
begin
    truncate data.lunch_votes, data.lunch_participants, data.lunch_invites, data.lunch_plans;
    for e in select * from data.events where stream like 'lunch:%' order by id loop
        perform internal.apply_lunch_event(e);
    end loop;
end $$;
