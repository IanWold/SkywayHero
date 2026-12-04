-- GET /  The skyway map. The search box (with Discover) and the account menu in the
-- top bar lead everywhere else.

create or replace function api.home() returns api."text/html"
language sql stable as $$
    select internal.page(
        title => 'Minneapolis skyway guide',
        body => '<h1 class="visually-hidden">Skyway map</h1>
',
        main_class => '',
        map => internal.map_svg()
    )
$$;
