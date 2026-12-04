-- POST /rpc/login  Check the password and set the session cookie.

create or replace function api.login(email text, password text, next text default '/') returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    uid bigint;
begin
    select u.id
    into uid
    from data.users u
    where u.email = lower(trim(login.email))
        and u.pw_hash = public.crypt(login.password, u.pw_hash);

    if uid is null then
        return internal.alert('Wrong email or password.');
    end if;

    perform internal.start_session(uid);
    perform internal.redirect(internal.safe_next(login.next));
    return '';
end $$;
