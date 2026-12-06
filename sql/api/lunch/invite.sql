-- POST /rpc/lunch_invite  Email someone the plan's link: an email address, or someone's
-- username (a username has no @). A username's invite goes to their primary address,
-- which the plan doesn't show.

create or replace function api.lunch_invite(code text, invitee text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p       data.lunch_plans := internal.my_plan(lunch_invite.code);
    err     text := internal.lunch_guard(p, false, false);
    typed   text := trim(lunch_invite.invitee);
    uid     bigint;
    shown   text;
    addr    text;
    payload jsonb;
    me      text;
    origin  text := coalesce(private.secret('app_origin'), '');
begin
    if err is not null then
        return internal.reject(err);
    end if;

    if strpos(typed, '@') > 0 then
        addr := lower(typed);

        if addr !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
            return internal.reject('That email address doesn''t look right.');
        elsif exists (select 1 from data.lunch_invites i where i.plan_id = p.id and i.email = addr) then
            return internal.reject('Already invited.');
        end if;

        shown := addr;
        payload := jsonb_build_object('email', addr);
    else
        select u.id, u.username, e.email into uid, shown, addr
            from data.users u
                join data.user_emails e on e.user_id = u.id and e.is_primary
            where lower(u.username) = lower(typed);

        if uid is null then
            return internal.reject('No one has that username. Invite them by email instead.');
        elsif exists (select 1 from data.lunch_participants lp where lp.plan_id = p.id and lp.user_id = uid) then
            return internal.reject(shown || ' is already coming.');
        elsif exists (select 1 from data.lunch_invites i where i.plan_id = p.id and i.user_id = uid) then
            return internal.reject('Already invited.');
        end if;

        payload := jsonb_build_object('user_id', uid);
    end if;

    select u.username into me from data.users u where u.id = internal.uid();

    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type => 'InviteSent',
        e_payload => payload || jsonb_build_object('invited_by', internal.uid())
    );

    perform internal.queue_mail(
        to_email => addr,
        subject => me || ' invited you to lunch',
        html => internal.email_html(
            heading => p.title,
            body_html => internal.tpl(
                template =>
                    case
                        when p.status = 'decided'
                            then '<p>{{who}} invited you to lunch at {{place}} on {{when}}. Open the link to join and get a route through the skyway.</p>'
                        when p.choose_by = 'votes'
                            then '<p>{{who}} invited you to lunch on {{when}}. Open the link to join, vote on where to go, and get a route through the skyway.</p>'
                        else '<p>{{who}} invited you to lunch on {{when}}. Open the link to join, say what you''re in the mood for, and get a route through the skyway.</p>'
                    end,
                vals => jsonb_build_object(
                    'who', me,
                    'when', internal.fmt_when(p.lunch_at),
                    'place', (select b.name from data.businesses b where b.id = p.decided_business_id)
                )
            ),
            button_label => 'Join the lunch',
            button_url => origin || '/lunch/' || p.code
        )
    );

    perform internal.flash('Invite sent to ' || shown || '.');
    
    return api.lunch_body(lunch_invite.code);
end $$;
