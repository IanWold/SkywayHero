-- GET /admin/places/new, /admin/places/<slug>  Admin form to add or edit a place.

create or replace function api.business_edit(slug text default '') returns api."text/html"
language plpgsql stable as $fn$
declare
    b data.businesses;
begin
    if not internal.is_admin() then
        return internal.admins_only('add or edit places');
    end if;
    if business_edit.slug <> '' then
        select * into b from data.businesses x where x.slug = business_edit.slug;
        if not found then
            return internal.not_found('place');
        end if;
    end if;

    return internal.page(
        title => coalesce('Edit ' || b.name, 'Add a place'),
        body => internal.tpl(
            template => $html$
<header class="mb-6"><h1>{{heading}}</h1>{{{closed}}}</header>
<div class="row"><form class="card col-8" hx-post="/rpc/business_save" hx-target="#edit-msg" autocomplete="off">
    <input type="hidden" name="id" value="{{id}}">
    <input type="hidden" name="version" value="{{version}}">
    <div class="row">
        <label data-field class="col-6">Name <input name="name" value="{{name}}" required maxlength="100"></label>
        <label data-field class="col-6">URL name <input name="slug" value="{{slug}}" pattern="[a-z0-9\-]*" placeholder="made from the name"></label>
    </div>
    <div class="row">
        <label data-field class="col-6">Building <select name="building_id" required>{{{buildings}}}</select></label>
        <label data-field class="col-6">Category <select name="category_id" required>{{{categories}}}</select></label>
    </div>
    <div class="row">
        <label data-field class="col-4">Floor <input name="level" type="number" min="-2" max="60" value="{{level}}"></label>
        <label data-field class="col-4">Suite <input name="suite" value="{{suite}}"></label>
        <label data-field class="col-4">Price <select name="price">{{{prices}}}</select></label>
    </div>
    <label data-field>Description <textarea name="description" rows="3">{{description}}</textarea></label>
    <label data-field>Extra search words <input name="tags" value="{{tags}}" placeholder="pho, banh mi, vegan"></label>
    {{{diets}}}
    <div class="row">
        <label data-field class="col-4">Hours <input name="hours_note" value="{{hours_note}}" placeholder="Mon-Fri 7am-3pm"></label>
        <label data-field class="col-4">Phone <input name="phone" value="{{phone}}"></label>
        <label data-field class="col-4">Website <input name="website" type="url" value="{{website}}" placeholder="https://"></label>
    </div>
    <div id="edit-msg"></div>
    <button type="submit">Save</button>
</form></div>
{{{close_button}}}$html$,

            vals => jsonb_build_object(
                'heading', coalesce('Edit ' || b.name, 'Add a place'),
                'closed',
                    case when b.deleted_at is not null
                        then '<p>' || internal.badge('Marked closed', 'danger') || '</p>'
                        else ''
                    end,
                'id', b.id,
                'version', b.version,
                'name', b.name,
                'slug', b.slug,
                'buildings', internal.building_options(
                    selected => b.building_id,
                    blank => case when b.id is null then 'Choose a building' end
                ),
                'categories',
                    case when b.id is null then internal.option('', 'Choose a category') else '' end
                        || (
                            select string_agg(
                                internal.option(c.id::text, c.name, c.id = b.category_id),
                                ''
                                order by k.ord, c.name
                            )
                            from data.categories c
                                join internal.kinds() k on k.slug = c.kind
                        ),
                'level', coalesce(b.level, 2),
                'suite', b.suite,
                'prices', (
                    select string_agg(internal.option(v, label, v = coalesce(b.price::text, '')), '' order by v)
                    from (values ('', 'Not set'), ('1', '$'), ('2', '$$'), ('3', '$$$')) o(v, label)
                ),
                'description', b.description,
                'tags', b.tags,
                'diets', internal.diet_fieldset(
                    legend => 'Dietary options',
                    hint => 'What the place says it offers. Lunch suggestions look for them.',
                    selected => b.diets
                ),
                'hours_note', b.hours_note,
                'phone', b.phone,
                'website', b.website,
                'close_button',
                    case when b.id is not null and b.deleted_at is null
                        then internal.tpl(
                            template => $t$<p class="mt-4"><button class="outline small" data-variant="danger" hx-post="/rpc/business_close" hx-vals='{{{vals}}}' hx-confirm="Mark {{name}} as closed? It disappears from listings; reviews are kept.">Mark as closed</button></p>$t$,
                            vals => jsonb_build_object(
                                'vals', internal.hx_vals(jsonb_build_object('id', b.id)),
                                'name', b.name
                            )
                        )
                        else ''
                    end
            )
        )
    );
end $fn$;
