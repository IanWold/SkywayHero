-- POST /rpc/business_save  Admin saves a place.

-- Each dietary option is a checkbox of its own, sent only when it's ticked.

create or replace function api.business_save(
    id text,
    version text,
    name text,
    slug text,
    building_id bigint,
    category_id bigint,
    level text,
    suite text,
    price text,
    description text,
    tags text,
    hours_note text,
    phone text,
    website text,
    vegetarian text default '',
    vegan text default '',
    gluten_free text default '',
    halal text default '',
    kosher text default ''
)
returns api."text/html"
language plpgsql as $$
declare
    s        text := coalesce(nullif(internal.slugify(business_save.slug), ''), internal.slugify(business_save.name));
    options  text[] := internal.diet_list(
        vegetarian => business_save.vegetarian,
        vegan => business_save.vegan,
        gluten_free => business_save.gluten_free,
        halal => business_save.halal,
        kosher => business_save.kosher
    );
    new_slug text;
begin
    if not internal.is_admin() then
        return internal.alert('Only admins can edit places.');
    elsif trim(business_save.name) = '' or s = '' then
        return internal.alert('A name is required.');
    elsif business_save.website <> '' and internal.safe_url(business_save.website) is null then
        return internal.alert('The website must start with http:// or https://');
    end if;

    begin
        if business_save.id = '' then
            insert into data.businesses (
                slug,
                building_id,
                category_id,
                name,
                level,
                suite,
                price,
                description,
                tags,
                hours_note,
                phone,
                website,
                diets
            )
            values (
                s,
                business_save.building_id,
                business_save.category_id,
                trim(business_save.name),
                coalesce(nullif(business_save.level, '')::smallint, 2),
                nullif(trim(business_save.suite), ''),
                nullif(business_save.price, '')::smallint,
                nullif(trim(business_save.description), ''),
                nullif(trim(business_save.tags), ''),
                nullif(trim(business_save.hours_note), ''),
                nullif(trim(business_save.phone), ''),
                nullif(trim(business_save.website), ''),
                options
            )
            returning businesses.slug into new_slug;
        else
            -- Optimistic concurrency: only update the version this form was rendered from.
            update data.businesses b
            set
                slug = s,
                building_id = business_save.building_id,
                category_id = business_save.category_id,
                name = trim(business_save.name),
                level = coalesce(nullif(business_save.level, '')::smallint, 2),
                suite = nullif(trim(business_save.suite), ''),
                price = nullif(business_save.price, '')::smallint,
                description = nullif(trim(business_save.description), ''),
                tags = nullif(trim(business_save.tags), ''),
                hours_note = nullif(trim(business_save.hours_note), ''),
                phone = nullif(trim(business_save.phone), ''),
                website = nullif(trim(business_save.website), ''),
                diets = options,
                version = b.version + 1
            where b.id = business_save.id::bigint and b.version = business_save.version::int
            returning b.slug into new_slug;
            if new_slug is null then
                return internal.alert('Someone else saved this place while you were editing. <a href="">Reload</a> to see their changes, then try again.');
            end if;
        end if;
    exception when unique_violation then
        return internal.alert('Another place already uses that URL name.');
    end;

    perform internal.redirect('/places/' || new_slug);
    return '';
end $$;
