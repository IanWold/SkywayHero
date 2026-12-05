-- POST /rpc/account_save  Save your username, building and dietary needs.

-- Each dietary need is a checkbox of its own, sent only when it's ticked.
create or replace function api.account_save(
    username text,
    home text default '',
    vegetarian text default '',
    vegan text default '',
    gluten_free text default '',
    halal text default '',
    kosher text default ''
)
returns api."text/html"
language plpgsql as $$
declare
    who text := trim(account_save.username);
begin
    if who !~ '^[A-Za-z0-9._-]{2,30}$' then
        perform internal.flash('Use 2 to 30 letters, numbers, dots, dashes or underscores for your username.', 'error');
        return internal.account_form();
    end if;
    begin
        update data.users u
        set
            username = who,
            home_building_id = nullif(account_save.home, '')::bigint,
            diets = internal.diet_list(
                vegetarian => account_save.vegetarian,
                vegan => account_save.vegan,
                gluten_free => account_save.gluten_free,
                halal => account_save.halal,
                kosher => account_save.kosher
            )
        where u.id = internal.uid();
    exception when unique_violation then
        perform internal.flash('That username is taken. Try another.', 'error');
        return internal.account_form();
    end;
    perform internal.flash('Saved.');
    return internal.account_form();
end $$;
