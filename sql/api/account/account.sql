-- GET /account  Your username, building and email addresses.

create or replace function api.account() returns api."text/html"
language plpgsql stable as $$
begin
    if internal.uid() is null then
        return internal.page('Account', internal.login_prompt('see your account', '/account'));
    end if;
    return internal.page(
        title => 'Account',
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-6 offset-3">
    <h1>Your account</h1>
    {{{form}}}
    {{{emails}}}
    <p class="mt-4"><a href="/lunch">Your lunch plans</a></p>
</div></div>$html$,

            vals => jsonb_build_object('form', internal.account_form(), 'emails', internal.account_emails())
        )
    );
end $$;
