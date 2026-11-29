-- GET /places  Search results, dropping down from the search box over the map. The
-- search box is the top bar's (#search); the category and sort menus are here, and
-- the results update as you type in either.

create or replace function api.places(q text default '', category text default '', sort text default '')
returns api."text/html"
language sql stable as $$
  select internal.page(coalesce((select k.label from internal.kinds() k where k.slug = category), 'Search'), format($html$
<h1 class="visually-hidden">Search results</h1>
<form id="filters" class="mb-4" action="/places" method="get"
      hx-get="/rpc/place_results" hx-target="#results" hx-trigger="input delay:250ms from:#search, change, submit" hx-include="#search">
  <div class="hstack gap-2">
    <select name="category" aria-label="Category">%s</select>
    <select name="sort" aria-label="Sort by">%s</select>
    %s
  </div>
</form>
<div id="results">%s</div>
$html$,
    internal.category_options(category),
    internal.sort_options(sort),
    internal.panel_close('Close search'),
    internal.place_results_html(q, category, sort)),
    main_class => 'search-panel', map => internal.map_svg(), q => q)
$$;
