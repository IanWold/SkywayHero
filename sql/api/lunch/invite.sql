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
  perform internal.emit('lunch:' || p.id, 'InviteSent', jsonb_build_object('email', addr, 'invited_by', internal.uid()));
  perform internal.queue_mail(addr, me || ' invited you to lunch',
    internal.email_html(p.title,
      internal.tpl('<p>{{who}} invited you to lunch on {{when}}. Open the link to join, vote on where to go, and get a route through the skyway.</p>',
                   jsonb_build_object('who', me, 'when', internal.fmt_when(p.lunch_at))),
      'Join the lunch', origin || '/lunch/' || p.code));
  perform internal.flash('Invite sent to ' || addr || '.');
  return api.lunch_body(lunch_invite.code);
end $$;
