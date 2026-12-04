-- POST /rpc/account_save  Save your name and building.

create or replace function api.account_save(display_name text, home text default '') returns api."text/html"
language plpgsql as $$
begin
    if trim(account_save.display_name) = '' then
        perform internal.flash('Your name can''t be empty.', 'error');
        return internal.account_form();
    end if;
    update data.users u
    set
        display_name = trim(account_save.display_name),
        home_building_id = nullif(account_save.home, '')::bigint
    where u.id = internal.uid();
    perform internal.flash('Saved.');
    return internal.account_form();
end $$;
