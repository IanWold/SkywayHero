-- Form controls shared by several pages.

create or replace function internal.building_options(selected bigint, blank text default null) returns text
language sql stable as $$
  select coalesce('<option value="">' || internal.h(blank) || '</option>', '') ||
         coalesce(string_agg(format('<option value="%s"%s>%s</option>', b.id,
                    case when b.id = selected then ' selected' else '' end, internal.h(b.name)),
                  '' order by b.name), '')
    from data.buildings b
$$;

create or replace function internal.building_slug_options(selected text, blank text default null) returns text
language sql stable as $$
  select coalesce('<option value="">' || internal.h(blank) || '</option>', '') ||
         coalesce(string_agg(format('<option value="%s"%s>%s</option>', b.slug,
                    case when b.slug = selected then ' selected' else '' end, internal.h(b.name)),
                  '' order by b.name), '')
    from data.buildings b
$$;

-- The search's category menu: everything, or one of the six kinds of places.
-- Cuisines and kinds of store are found by typing them: the search matches
-- category names.
create or replace function internal.category_options(selected text) returns text
language sql stable as $$
  select '<option value="">All places</option>' ||
         string_agg(format('<option value="%s"%s>%s</option>', k.slug,
                           case when k.slug = selected then ' selected' else '' end, k.label), '' order by k.ord)
    from internal.kinds() k
$$;
