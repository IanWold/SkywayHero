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

create or replace function internal.category_options(selected text, blank text default null) returns text
language sql stable as $$
  select coalesce('<option value="">' || internal.h(blank) || '</option>', '') ||
         string_agg(format('<optgroup label="%s">%s</optgroup>', g.label, g.opts), '' order by g.ord)
    from (select k.ord, k.label,
                 string_agg(format('<option value="%s"%s>%s</option>', c.slug,
                              case when c.slug = selected then ' selected' else '' end, internal.h(c.name)),
                            '' order by c.name) as opts
            from data.categories c
            join (values (1, 'food', 'Food and drink'), (2, 'shop', 'Shops'), (3, 'service', 'Services'))
                   k(ord, kind, label) on k.kind = c.kind
           group by k.ord, k.label) g
$$;
