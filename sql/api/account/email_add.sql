-- POST /rpc/account_email_add  Add an email address to your account.

create or replace function api.account_email_add(email text) returns api."text/html"
language plpgsql as $$
declare
    addr text := lower(trim(account_email_add.email));
begin
    -- Row-level security shows only your own addresses, so an address on someone
    -- else's account shows up as a unique violation instead.
    if addr !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        return internal.reject('That email address doesn''t look right.');
    elsif exists (select 1 from data.user_emails e where e.email = addr) then
        return internal.reject('That email is already on your account.');
    end if;
    begin
        insert into data.user_emails (email, user_id) values (addr, internal.uid());
    exception when unique_violation then
        return internal.reject('That email is on another account.');
    end;
    perform internal.flash('Added.');
    return internal.account_emails();
end $$;
