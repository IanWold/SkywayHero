-- GET /account  Your name, email and building.

create or replace function api.account() returns api."text/html"
language plpgsql stable as $$
begin
  if internal.uid() is null then
    return internal.page('Account', internal.login_prompt('see your account', '/account'));
  end if;
  return internal.page('Account', internal.tpl($html$
<div class="row"><div class="col-6 offset-3">
<h1>Your account</h1>
{{{form}}}
<p class="mt-4"><a href="/lunch">Your lunch plans</a>{{{admin_links}}}</p>
</div></div>$html$, jsonb_build_object(
    'form', internal.account_form(),
    'admin_links', case when internal.is_admin() then ' · <a href="/admin/places/new">Add a place</a> · <a href="/admin/stats">Stats</a>' else '' end)));
end $$;
