-- The account form.

create or replace function internal.account_form() returns text
language sql stable as $$
  select format($html$
<form hx-post="/rpc/account_save" hx-target="this" hx-swap="outerHTML" class="stack card narrow">
  <label>Your name <input name="display_name" value="%s" required maxlength="60"></label>
  <label>Email <input value="%s" disabled></label>
  <label>Your building <select name="home">%s</select>
    <span class="muted small">Walking times and lunch suggestions start here.</span></label>
  <button type="submit">Save</button>
</form>$html$,
    internal.h(u.display_name), internal.h(internal.my_email()),
    internal.building_options(u.home_building_id, 'Not set'))
  from data.users u where u.id = internal.uid()
$$;
