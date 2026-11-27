-- POST /rpc/signup  Create an account, queue the welcome email, sign in.

create or replace function api.signup(display_name text, email text, password text, home text default '',
                                      next text default '/')
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
  uid     bigint;
  addr    text := lower(trim(signup.email));
  who     text := trim(signup.display_name);
  origin  text := coalesce(private.secret('app_origin'), '');
begin
  if addr !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return '<p class="error">That email address doesn''t look right.</p>';
  elsif length(signup.password) < 8 then
    return '<p class="error">Use at least 8 characters for your password.</p>';
  elsif who = '' or length(who) > 60 then
    return '<p class="error">Tell us your name (up to 60 characters).</p>';
  end if;

  begin
    insert into data.users (email, display_name, pw_hash, home_building_id)
    values (addr, who, public.crypt(signup.password, public.gen_salt('bf', 10)), nullif(signup.home, '')::bigint)
    returning id into uid;
  exception when unique_violation then
    return '<p class="error">There''s already an account with that email. <a href="/login">Sign in</a> instead?</p>';
  end;

  perform internal.queue_mail(addr, 'Welcome to SkywayHero',
    internal.email_html('Welcome, ' || who || '!',
      '<p>You can now rate places on the skyway, see walking times from your building, and plan lunch with coworkers.</p>',
      'Plan a lunch', origin || '/lunch'));

  perform internal.start_session(uid);
  perform internal.redirect(internal.safe_next(signup.next));
  return '';
end $$;
