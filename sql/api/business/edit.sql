-- GET /admin/places/new, /admin/places/<slug>  Admin form to add or edit a place.

create or replace function api.business_edit(slug text default '') returns api."text/html"
language plpgsql stable as $fn$
declare
  b data.businesses;
begin
  if not internal.is_admin() then
    perform internal.set_status(403);
    return internal.page('Admins only',
      '<div class="row"><section class="card col-6 offset-3 align-center"><h1>Admins only</h1><p>Only admins can add or edit places.</p></section></div>');
  end if;
  if business_edit.slug <> '' then
    select * into b from data.businesses x where x.slug = business_edit.slug;
    if not found then
      return internal.not_found('place');
    end if;
  end if;

  return internal.page(coalesce('Edit ' || b.name, 'Add a place'), format($html$
<header class="mb-6"><h1>%s</h1>%s</header>
<div class="row"><form class="card col-8" hx-post="/rpc/business_save" hx-target="#edit-msg" autocomplete="off">
  <input type="hidden" name="id" value="%s">
  <input type="hidden" name="version" value="%s">
  <div class="row">
    <label data-field class="col-6">Name <input name="name" value="%s" required maxlength="100"></label>
    <label data-field class="col-6">URL name <input name="slug" value="%s" pattern="[a-z0-9\-]*" placeholder="made from the name"></label>
  </div>
  <div class="row">
    <label data-field class="col-6">Building <select name="building_id" required>%s</select></label>
    <label data-field class="col-6">Category <select name="category_id" required>%s</select></label>
  </div>
  <div class="row">
    <label data-field class="col-4">Floor <input name="level" type="number" min="-2" max="60" value="%s"></label>
    <label data-field class="col-4">Suite <input name="suite" value="%s"></label>
    <label data-field class="col-4">Price <select name="price">%s</select></label>
  </div>
  <label data-field>Description <textarea name="description" rows="3">%s</textarea></label>
  <label data-field>Extra search words <input name="tags" value="%s" placeholder="pho, banh mi, vegan"></label>
  <div class="row">
    <label data-field class="col-4">Hours <input name="hours_note" value="%s" placeholder="Mon-Fri 7am-3pm"></label>
    <label data-field class="col-4">Phone <input name="phone" value="%s"></label>
    <label data-field class="col-4">Website <input name="website" type="url" value="%s" placeholder="https://"></label>
  </div>
  <div id="edit-msg"></div>
  <button type="submit">Save</button>
</form></div>
%s$html$,
    coalesce('Edit ' || internal.h(b.name), 'Add a place'),
    case when b.deleted_at is not null then '<p><span class="badge" data-variant="danger">Marked closed</span></p>' else '' end,
    coalesce(b.id::text, ''), coalesce(b.version::text, ''),
    internal.h(b.name), internal.h(b.slug),
    internal.building_options(b.building_id, case when b.id is null then 'Choose a building' end),
    coalesce(case when b.id is null then '<option value="">Choose a category</option>' end, '') ||
      (select string_agg(format('<option value="%s"%s>%s</option>', c.id,
                                case when c.id = b.category_id then ' selected' else '' end, internal.h(c.name)),
                         '' order by k.ord, c.name)
         from data.categories c
         join internal.kinds() k on k.slug = c.kind),
    coalesce(b.level, 2),
    internal.h(b.suite),
    (select string_agg(format('<option value="%s"%s>%s</option>', v,
                              case when v = coalesce(b.price::text, '') then ' selected' else '' end, label), '' order by v)
       from (values ('', 'Not set'), ('1', '$'), ('2', '$$'), ('3', '$$$'), ('4', '$$$$')) o(v, label)),
    internal.h(b.description), internal.h(b.tags), internal.h(b.hours_note), internal.h(b.phone), internal.h(b.website),
    case when b.id is not null and b.deleted_at is null then format(
      '<p class="mt-4"><button class="outline small" data-variant="danger" hx-post="/rpc/business_close" hx-vals=''{"id": %s}'' '
      'hx-confirm="Mark %s as closed? It disappears from listings; reviews are kept.">Mark as closed</button></p>',
      b.id, internal.h(b.name)) else '' end));
end $fn$;
