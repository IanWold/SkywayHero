-- The page layout and page-level pieces. Styled by Oat (static/oat.min.css), with
-- static/site.css for what Oat doesn't cover.

-- The right of the top bar: your account menu, or Help, Sign in and Join.
create or replace function internal.whobox() returns text
language sql stable as $$
  select coalesce(
    (select format(
       '<ot-dropdown><button class="ghost icon" popovertarget="account-menu" aria-label="Account menu">%s</button><menu popover id="account-menu">'
       '<a role="menuitem" class="unstyled" href="/lunch">My lunches</a>'
       '<a role="menuitem" class="unstyled" href="/reviews">My reviews</a><hr>'
       '<a role="menuitem" class="unstyled" href="/account">My account</a><hr>'
       '<a role="menuitem" class="unstyled" href="/help">Help + About</a>'
       '<a role="menuitem" class="unstyled" href="/support">Support SkywayHero</a><hr>'
       '<button role="menuitem" class="ghost" hx-post="/rpc/logout">Sign out</button></menu></ot-dropdown>',
       internal.avatar(u.display_name))
       from data.users u where u.id = internal.uid()),
    '<a class="button ghost small" href="/help">Help</a><a class="button ghost small" href="/login">Sign in</a>'
    '<a class="button small" href="/signup">Join</a>')
$$;

-- The search box in the top bar: the input, then Search and Find a route. Clicking
-- into it while it's empty opens Discover, the kinds of places to browse (CSS only,
-- see site.css).
create or replace function internal.search_box(q text) returns text
language sql stable as $$
  select format(
    '<form role="search" action="/places" method="get" autocomplete="off"><fieldset class="group">'
    '<input type="search" id="search" name="q"%s placeholder="Pho, salad, pharmacy, a building..." aria-label="Search places">'
    '<button type="submit" class="outline icon" aria-label="Search">%s</button>'
    '<a class="button outline icon" href="/route" aria-label="Find a route">%s</a>'
    '</fieldset><div class="discover" tabindex="-1"><p><small class="text-light">Discover</small></p><nav aria-label="Discover">%s</nav></div></form>',
    coalesce(' value="' || internal.h(nullif(q, '')) || '"', ''),
    internal.icon('search'), internal.icon('route'),
    (select string_agg(format('<a class="button outline small" href="/places?category=%s">%s%s</a>',
                              k.slug, internal.icon(k.slug), k.label), '' order by k.ord)
       from internal.kinds() k))
$$;

-- On map pages, signed in: today's lunch you're planning (still voting), the soonest
-- if there are several, opening the plan. plpgsql because signed-out visitors can't
-- read lunch plans at all, so the query mustn't run for them.
create or replace function internal.lunch_status() returns text
language plpgsql stable as $$
declare
  p data.lunch_plans;
  t text;
begin
  if internal.uid() is null then
    return '';
  end if;
  -- Row-level security: only plans you take part in.
  select * into p from data.lunch_plans x
   where x.status = 'open'
     and (x.lunch_at at time zone 'America/Chicago')::date = (now() at time zone 'America/Chicago')::date
   order by x.lunch_at limit 1;
  if p.id is null then
    return '';
  end if;
  t := to_char(p.lunch_at at time zone 'America/Chicago', 'FMHH12:MI AM');
  return format('<a class="button outline lunch-status" href="/lunch/%s" aria-label="%s, today at %s, voting">'
                '<strong>%s</strong><span>%s</span>%s</a>',
                p.code, internal.h(p.title), t, internal.h(p.title), t, internal.status_badge(p.status));
end $$;

-- A whole page. Pages with a map (home, search, a building, a place, a route) pass
-- the map's SVG: the map then fills the window, and the page's <main> (main_class:
-- panel, panel with-map, search-panel, or '' on home) sits over it, with the map's
-- footer (today's lunch, the zoom buttons) at the bottom. Other pages are an ordinary
-- container. q fills in the search box.
create or replace function internal.page(title text, body text, main_class text default 'container',
                                         map text default null, q text default null) returns text
language sql stable as $$
  select format($html$<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>%1$s · SkywayHero</title>
  <link rel="stylesheet" href="/static/oat.min.css">
  <link rel="stylesheet" href="/static/site.css">
  <script src="/static/htmx.min.js" defer></script>
  <script src="/static/htmx-ext-sse.js" defer></script>
  <script src="/static/oat.min.js" defer></script>
  <script src="/static/panzoom.min.js" defer></script>
  <script src="/static/app.js" defer></script>
</head>
<body%2$s>
  <header data-topnav>
    <a class="unstyled" href="/"><strong>SkywayHero</strong></a>
    %3$s
    <div class="who hstack gap-2">%4$s</div>
  </header>
  %5$s<main%6$s>%7$s</main>
  %8$s
</body>
</html>$html$,
    internal.h(title),
    case when map is not null then ' class="map-page"' else '' end,
    internal.search_box(q),
    internal.whobox(),
    coalesce('<div class="map-full"><div class="mapwrap"><div class="map-view">' || map || '</div></div></div>' || chr(10) || '  ', ''),
    coalesce(' class="' || nullif(main_class, '') || '"', ''),
    body,
    case when map is not null then format(
      '<footer class="map-foot">%s<menu class="buttons map-zoom" aria-label="Map zoom" hidden>'
      '<li><button class="outline icon" data-map-zoom="in" aria-label="Zoom in">%s</button></li>'
      '<li><button class="outline icon" data-map-zoom="out" aria-label="Zoom out">%s</button></li>'
      '</menu></footer>', internal.lunch_status(), internal.icon('zoom-in'), internal.icon('zoom-out'))
    else '<footer class="container align-center text-light mt-8 mb-8"><small>Minneapolis skyway guide. '
         'Map and business data in this build are samples, not surveyed.</small></footer>' end)
$$;

-- The close button at the top right of a panel over the map, back to the map.
create or replace function internal.panel_close(label text default 'Back to the map') returns text
language sql immutable as $$
  select format('<a class="button ghost icon panel-close" href="/" aria-label="%1$s">%2$s</a>', internal.h(label), internal.icon('close'))
$$;

create or replace function internal.not_found(what text) returns text
language plpgsql as $$
begin
  perform internal.set_status(404);
  return internal.page('Not found', format(
    '<section class="card align-center"><h1>Not found</h1><p>We couldn''t find that %s.</p><p><a href="/">Back to the start</a></p></section>',
    internal.h(what)));
end $$;

create or replace function internal.admins_only(what text) returns text
language plpgsql as $$
begin
  perform internal.set_status(403);
  return internal.page('Admins only', format(
    '<div class="row"><section class="card col-6 offset-3 align-center"><h1>Admins only</h1><p>Only admins can %s.</p></section></div>',
    internal.h(what)));
end $$;

create or replace function internal.login_prompt(what text, next text) returns text
language sql immutable as $$
  select format(
    '<div class="row"><section class="card col-6 offset-3 align-center"><h1>Sign in to %1$s</h1>
       <p>You need an account for this. It takes a few seconds.</p>
       <p class="hstack justify-center"><a class="button" href="/login?next=%2$s">Sign in</a>
       <a class="button outline" href="/signup?next=%2$s">Create an account</a></p></section></div>',
    internal.h(what), internal.urlencode(next))
$$;
