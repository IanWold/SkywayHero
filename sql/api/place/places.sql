-- GET /places  Search and browse places.

create or replace function api.places(q text default '', category text default '', sort text default '')
returns api."text/html"
language sql stable as $$
  select internal.page('Places', format($html$
<section class="page-head">
  <h1>Places on the skyway</h1>
  <p class="lead">Restaurants, shops and services you can reach without going outside.</p>
</section>
<form id="filters" class="filters" action="/places" method="get"
      hx-get="/rpc/place_results" hx-target="#results" hx-trigger="input delay:250ms, change, submit">
  <input type="search" name="q" value="%s" placeholder="Try pho, salad, pharmacy or a building" aria-label="Search places">
  <select name="category" aria-label="Category">%s</select>
  <select name="sort" aria-label="Sort by">%s</select>
  <button type="submit">Search</button>
</form>
<div id="results">%s</div>$html$,
    internal.h(q),
    internal.category_options(category, 'All categories'),
    internal.sort_options(sort),
    internal.place_results_html(q, category, sort)), 'places')
$$;
