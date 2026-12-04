-- GET /account  Your username, building and email addresses.

create or replace function api.account() returns api."text/html"
language plpgsql stable as $$
begin
    if internal.uid() is null then
        return internal.page('Account', internal.login_prompt('see your account', '/account'));
    end if;
    return internal.account_page(
        title => 'Account',
        path => '/account',
        body_html => internal.tpl(
            template => $html$
{{{form}}}
{{{emails}}}$html$,

            vals => jsonb_build_object('form', internal.account_form(), 'emails', internal.account_emails())
        )
    );
end $$;
