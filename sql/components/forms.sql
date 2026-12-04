-- Form controls shared by several pages.

create or replace function internal.building_options(selected bigint, blank text default null) returns text
language sql stable as $$
    select case when blank is not null then internal.option('', blank) else '' end
        || coalesce(string_agg(internal.option(b.id::text, b.name, b.id = selected), '' order by b.name), '')
    from data.buildings b
$$;

create or replace function internal.building_slug_options(selected text, blank text default null) returns text
language sql stable as $$
    select case when blank is not null then internal.option('', blank) else '' end
        || coalesce(string_agg(internal.option(b.slug, b.name, b.slug = selected), '' order by b.name), '')
    from data.buildings b
$$;

-- The search's category menu: everything, or one of the six kinds of places.
-- Cuisines and kinds of store are found by typing them: the search matches
-- category names.
create or replace function internal.category_options(selected text) returns text
language sql stable as $$
    select internal.option('', 'All places')
        || string_agg(internal.option(k.slug, k.label, k.slug = selected), '' order by k.ord)
    from internal.kinds() k
$$;
