-- GET /places  Search results, dropping down from the search box over the map. The
-- search box is the top bar's (#search); the category and sort menus are here, and
-- the results update as you type in either.

create or replace function api.places(q text default '', category text default '', sort text default '')
returns api."text/html"
language sql stable as $$
    select internal.page(
        title => coalesce((select k.label from internal.kinds() k where k.slug = category), 'Search'),
        body => internal.tpl(
            template => $html$
<h1 class="visually-hidden">Search results</h1>

<form id="filters" class="mb-4" action="/places" method="get" hx-get="/rpc/place_results" hx-target="#results" hx-trigger="input delay:250ms from:#search, change, submit" hx-include="#search">
    <div class="hstack gap-2">
        <select name="category" aria-label="Category">{{{categories}}}</select>
        <select name="sort" aria-label="Sort by">{{{sorts}}}</select>
        {{{close}}}
    </div>
</form>
<div id="results">{{{results}}}</div>
$html$,

            vals => jsonb_build_object(
                'categories', internal.category_options(category),
                'sorts', internal.sort_options(sort),
                'close', internal.panel_close('Close search'),
                'results', internal.place_results_html(q, category, sort)
            )
        ),

        main_class => 'search-panel',
        map => internal.map_svg(),
        q => q
    )
$$;
