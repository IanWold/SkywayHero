-- GET /  Search box and top-rated lunch places.

create or replace function api.home() returns api."text/html"
language plpgsql stable as $$
declare
  top    text;
  n_bldg int;
  n_link int;
  n_biz  int;
begin
  select coalesce(string_agg(internal.place_card(t.slug, t.name, t.cat, t.bname, t.price,
                                                 t.avg_rating, t.reviews, null), '' order by t.ord), '')
    into top
    from (select b.slug, b.name, c.name as cat, bl.name as bname, b.price, r.avg_rating, r.reviews,
                 row_number() over (order by r.avg_rating desc, r.reviews desc, b.name) as ord
            from data.live_businesses b
            join data.categories c on c.id = b.category_id and c.kind = 'food'
            join data.buildings bl on bl.id = b.building_id
            join data.business_ratings r on r.business_id = b.id
           order by ord
           limit 6) t;

  select count(*) into n_bldg from data.buildings;
  select count(*) into n_link from data.skyway_links;
  select count(*) into n_biz from data.live_businesses;

  return internal.page('Minneapolis skyway guide', format($html$
<section class="hero">
  <h1>Lunch, sorted.<br>No coat required.</h1>
  <p class="lead">Find restaurants and shops along the Minneapolis skyway, see how far they are from your desk, and pick a place with your coworkers.</p>
  <form class="search-big" action="/places" method="get">
    <input type="search" name="q" placeholder="Pho, salad, pharmacy, a building..." aria-label="Search places">
    <button type="submit">Search</button>
  </form>
  <p class="actions">
    <a class="button" href="/lunch">Plan a group lunch</a>
    <a class="button ghost" href="/route">Find a route</a>
  </p>
</section>
<section>
  <h2>Top rated for lunch</h2>
  %s
</section>
<p class="stats">%s buildings · %s skyways · %s places</p>$html$,
    case when top = '' then '<p class="empty">No ratings yet. <a href="/places">Browse places</a> and be the first.</p>'
         else '<ul class="places">' || top || '</ul>' end,
    n_bldg, n_link, n_biz));
end $$;
