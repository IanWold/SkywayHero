-- Text search helpers.

create or replace function internal.like_pattern(q text) returns text
language sql immutable as $$
    select '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%'
$$;

-- 'pho noodle' -> 'pho':* & 'noodl':*  (prefix match for search-as-you-type)
create or replace function internal.prefix_query(q text) returns tsquery
language sql stable as $$
    select case when words <> '' and numnode(to_tsquery('english', words)) > 0
        then to_tsquery('english', words)
    end
    from (
        select coalesce(string_agg(w || ':*', ' & '), '') as words
        from regexp_split_to_table(lower(coalesce(q, '')), '[^[:alnum:]]+') w
        where w <> ''
    ) s
$$;

-- The six kinds of places, in the order Discover and the category menu show them.
-- data.categories.kind holds the slug, which is also what /places?category= takes.
create or replace function internal.kinds() returns table (ord int, slug text, label text)
language sql immutable as $$
    values
        (1, 'restaurants', 'Restaurants'),
        (2, 'cafes', 'Cafes'),
        (3, 'landmarks', 'Landmarks'),
        (4, 'shops', 'Shops'),
        (5, 'services', 'Services'),
        (6, 'hotels', 'Hotels')
$$;
