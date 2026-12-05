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

-- The dietary checkboxes, in a fieldset: your needs on the account page, a place's
-- options in the admin form. Each box is named after its diet (internal.diets()).
create or replace function internal.diet_fieldset(legend text, hint text, selected text[]) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<fieldset data-field>
    <legend>{{legend}}</legend>
    <div class="hstack gap-4">{{{boxes}}}</div>
    <small data-hint>{{hint}}</small>
</fieldset>$html$,

        vals => jsonb_build_object(
            'legend', legend,
            'hint', hint,
            'boxes', string_agg(
                internal.tpl(
                    template => '<label><input type="checkbox" name="{{slug}}" value="on"{{{checked}}}> {{label}}</label>',
                    vals => jsonb_build_object(
                        'slug', d.slug,
                        'label', d.label,
                        'checked', case when d.slug = any(selected) then ' checked' else '' end
                    )
                ),
                ''
                order by d.ord
            )
        )
    )
    from internal.diets() d
$$;

-- The food categories, for what you're in the mood for at lunch: any, or one of them.
create or replace function internal.cuisine_options(selected bigint) returns text
language sql stable as $$
    select internal.option('', 'Anything')
        || string_agg(internal.option(c.id::text, c.name, c.id = selected), '' order by c.name)
    from data.categories c
    where c.kind in ('restaurants', 'cafes')
$$;

-- The most you want to spend: any, or $ to $$$.
create or replace function internal.budget_options(selected smallint) returns text
language sql stable as $fn$
    select string_agg(internal.option(o.v, o.label, o.v = coalesce(selected::text, '')), '' order by o.v)
    from (values ('', 'Any price'), ('1', 'Up to $'), ('2', 'Up to $$'), ('3', 'Up to $$$')) o(v, label)
$fn$;
