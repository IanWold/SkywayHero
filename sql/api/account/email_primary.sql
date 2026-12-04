-- POST /rpc/account_email_primary  Make another of your addresses the one SkywayHero emails.

create or replace function api.account_email_primary(email text) returns api."text/html"
language plpgsql as $$
declare
    addr text := lower(trim(account_email_primary.email));
begin
    -- Row-level security: you see and change only your own addresses.
    if not exists (select 1 from data.user_emails e where e.email = addr) then
        return internal.reject('That email isn''t on your account.');
    end if;
    -- Two steps: the unique index allows only one primary address at a time.
    update data.user_emails e set is_primary = false where e.user_id = internal.uid() and e.is_primary;
    update data.user_emails e set is_primary = true where e.email = addr;
    perform internal.flash('Primary email changed.');
    return internal.account_emails();
end $$;
