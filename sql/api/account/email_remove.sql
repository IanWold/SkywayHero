-- POST /rpc/account_email_remove  Remove one of your email addresses (not the primary one).

create or replace function api.account_email_remove(email text) returns api."text/html"
language plpgsql as $$
begin
    delete from data.user_emails e
    where e.email = lower(trim(account_email_remove.email)) and not e.is_primary;
    if not found then
        return internal.reject('Your primary email can''t be removed.');
    end if;
    perform internal.flash('Removed.');
    return internal.account_emails();
end $$;
