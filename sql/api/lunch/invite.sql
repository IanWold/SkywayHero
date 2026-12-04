-- POST /rpc/lunch_invite  Email someone the plan's link.

create or replace function api.lunch_invite(code text, email text) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p      data.lunch_plans := internal.my_plan(lunch_invite.code);
    err    text := internal.lunch_guard(p, false, false);
    addr   text := lower(trim(lunch_invite.email));
    me     text;
    origin text := coalesce(private.secret('app_origin'), '');
begin
    if err is not null then
        return internal.reject(err);
    elsif addr !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        return internal.reject('That email address doesn''t look right.');
    elsif exists (select 1 from data.lunch_invites i where i.plan_id = p.id and i.email = addr) then
        return internal.reject('Already invited.');
    end if;

    select u.display_name into me from data.users u where u.id = internal.uid();
    perform internal.emit(
        e_stream => 'lunch:' || p.id,
        e_type => 'InviteSent',
        e_payload => jsonb_build_object('email', addr, 'invited_by', internal.uid())
    );
    perform internal.queue_mail(
        to_email => addr,
        subject => me || ' invited you to lunch',
        html => internal.email_html(
            heading => p.title,
            body_html => internal.tpl(
                template => '<p>{{who}} invited you to lunch on {{when}}. Open the link to join, vote on where to go, and get a route through the skyway.</p>',
                vals => jsonb_build_object('who', me, 'when', internal.fmt_when(p.lunch_at))
            ),
            button_label => 'Join the lunch',
            button_url => origin || '/lunch/' || p.code
        )
    );
    perform internal.flash('Invite sent to ' || addr || '.');
    return api.lunch_body(lunch_invite.code);
end $$;
