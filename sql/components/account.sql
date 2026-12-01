-- The account form.

create or replace function internal.account_form() returns text
language sql stable as $$
  select format($html$
<form hx-post="/rpc/account_save" hx-target="this" hx-swap="outerHTML" class="card" autocomplete="off">
  <label data-field>Your name <input name="display_name" value="%s" required maxlength="60"></label>
  <label data-field>Email <input value="%s" disabled></label>
  <label data-field>Your building <select name="home">%s</select>
    <small data-hint>Walking times and lunch suggestions start here.</small></label>
  <button type="submit">Save</button>
</form>$html$,
    internal.h(u.display_name), internal.h(internal.my_email()),
    internal.building_options(u.home_building_id, 'Not set'))
  from data.users u where u.id = internal.uid()
$$;
