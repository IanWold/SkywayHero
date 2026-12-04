-- POST /rpc/signup  Create an account, queue the welcome email, sign in.

create or replace function api.signup(
    username text,
    email text,
    password text,
    home text default '',
    next text default '/'
)
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    uid    bigint;
    addr   text := lower(trim(signup.email));
    who    text := trim(signup.username);
    taken  text;
    origin text := coalesce(private.secret('app_origin'), '');
begin
    if addr !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        return internal.alert('That email address doesn''t look right.');
    elsif length(signup.password) < 8 then
        return internal.alert('Use at least 8 characters for your password.');
    elsif who !~ '^[A-Za-z0-9._-]{2,30}$' then
        return internal.alert('Pick a username of 2 to 30 letters, numbers, dots, dashes or underscores.');
    end if;

    begin
        insert into data.users (username, pw_hash, home_building_id)
        values (who, public.crypt(signup.password, public.gen_salt('bf', 10)), nullif(signup.home, '')::bigint)
        returning id into uid;
        insert into data.user_emails (email, user_id, is_primary) values (addr, uid, true);
    exception when unique_violation then
        get stacked diagnostics taken := constraint_name;
        if taken = 'users_username_key' then
            return internal.alert('That username is taken. Try another.');
        end if;
        return internal.alert('There''s already an account with that email. <a href="/login">Sign in</a> instead?');
    end;

    perform internal.queue_mail(
        to_email => addr,
        subject => 'Welcome to SkywayHero',
        html => internal.email_html(
            heading => 'Welcome, ' || who || '!',
            body_html => '<p>You can now rate places on the skyway, see walking times from your building, and plan lunch with coworkers.</p>',
            button_label => 'Plan a lunch',
            button_url => origin || '/lunch'
        )
    );

    perform internal.start_session(uid);
    perform internal.redirect(internal.safe_next(signup.next));
    return '';
end $$;
