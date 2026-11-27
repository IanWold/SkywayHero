-- GET /account  Your name, email and building.

create or replace function api.account() returns api."text/html"
language plpgsql stable as $$
begin
  if internal.uid() is null then
    return internal.page('Account', internal.login_prompt('see your account', '/account'));
  end if;
  return internal.page('Account', format($html$
<section class="page-head narrow"><h1>Your account</h1></section>
%s
<p class="narrow actions"><a href="/lunch">Your lunch plans</a>%s</p>$html$,
    internal.account_form(),
    case when internal.is_admin() then ' · <a href="/admin/places/new">Add a place</a>' else '' end));
end $$;
