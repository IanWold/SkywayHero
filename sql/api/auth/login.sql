-- POST /rpc/login  Check the password and set the session cookie. You sign in with
-- your username or any of your email addresses (a username has no @, so they can't
-- be mistaken for each other).

create or replace function api.login(username_or_email text, password text, next text default '/')
returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    who text := lower(trim(login.username_or_email));
    uid bigint;
begin
    select u.id
    into uid
    from data.users u
    where (lower(u.username) = who or u.id = (select e.user_id from data.user_emails e where e.email = who))
        and u.pw_hash = public.crypt(login.password, u.pw_hash);

    if uid is null then
        return internal.alert('Wrong username, email or password.');
    end if;

    perform internal.start_session(uid);
    perform internal.redirect(internal.safe_next(login.next));
    return '';
end $$;
