-- The page layout and page-level pieces. Styled by Oat (static/oat.min.css), with
-- static/site.css for what Oat doesn't cover.

-- The right of the top bar: your account menu, or Help, Sign in and Join.
create or replace function internal.whobox() returns text
language sql stable as $$
    select coalesce(
        (
            select internal.tpl(
                template => $html$<ot-dropdown>
    <button class="ghost icon" popovertarget="account-menu" aria-label="Account menu">{{{avatar}}}</button>
    <menu popover id="account-menu">
        <a role="menuitem" class="unstyled" href="/lunch">My lunches</a>
        <a role="menuitem" class="unstyled" href="/reviews">My reviews</a><hr>
        <a role="menuitem" class="unstyled" href="/account">My account</a>{{{admin}}}<hr>
        <a role="menuitem" class="unstyled" href="/help">Help + About</a>
        <a role="menuitem" class="unstyled" href="/support">Support SkywayHero</a><hr>
        <button role="menuitem" class="ghost" hx-post="/rpc/logout">Sign out</button>
    </menu>
</ot-dropdown>$html$,

                vals => jsonb_build_object(
                    'avatar', internal.avatar(u.display_name),
                    'admin',
                        case when internal.is_admin()
                            then '<a role="menuitem" class="unstyled" href="/admin">Admin</a>'
                            else ''
                        end
                )
            )
            from data.users u
            where u.id = internal.uid()
        ),
        '<a class="button ghost small" href="/help">Help</a><a class="button ghost small" href="/login">Sign in</a>'
        '<a class="button small" href="/signup">Join</a>'
    )
$$;

-- The search box in the top bar: the input, then Search and Find a route. Clicking
-- into it while it's empty opens Discover, the kinds of places to browse (CSS only,
-- see site.css).
create or replace function internal.search_box(q text) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<form role="search" action="/places" method="get" autocomplete="off">
    <fieldset class="group">
        <input type="search" id="search" name="q" value="{{q}}" placeholder="Pho, salad, pharmacy, a building..." aria-label="Search places">
        <button type="submit" class="outline icon" aria-label="Search">{{{search_icon}}}</button>
        <a class="button outline icon" href="/route" aria-label="Find a route">{{{route_icon}}}</a>
    </fieldset>
    <div class="discover" tabindex="-1">
        <p><small class="text-light">Discover</small></p>
        <nav aria-label="Discover">{{{kinds}}}</nav>
    </div>
</form>$html$,

        vals => jsonb_build_object(
            'q', q,
            'search_icon', internal.icon('search'),
            'route_icon', internal.icon('route'),
            'kinds', (
                select string_agg(
                    internal.tpl(
                        template => '<a class="button outline small" href="/places?category={{slug}}">{{{icon}}}{{label}}</a>',
                        vals => jsonb_build_object('slug', k.slug, 'icon', internal.icon(k.slug), 'label', k.label)
                    ),
                    ''
                    order by k.ord
                )
                from internal.kinds() k
            )
        )
    )
$$;

-- On map pages, signed in: today's lunch you're planning (still voting), the soonest
-- if there are several, opening the plan. plpgsql because signed-out visitors can't
-- read lunch plans at all, so the query mustn't run for them.
create or replace function internal.lunch_status() returns text
language plpgsql stable as $$
declare
    p data.lunch_plans;
begin
    if internal.uid() is null then
        return '';
    end if;
    -- Row-level security: only plans you take part in.
    select *
    into p
    from data.lunch_plans x
    where x.status = 'open'
        and (x.lunch_at at time zone 'America/Chicago')::date = (now() at time zone 'America/Chicago')::date
    order by x.lunch_at
    limit 1;
    if p.id is null then
        return '';
    end if;
    return internal.tpl(
        template => $html$<a class="button outline lunch-status" href="/lunch/{{code}}" aria-label="{{title}}, today at {{time}}, voting"><strong>{{title}}</strong><span>{{time}}</span>{{{badge}}}</a>$html$,
        vals => jsonb_build_object(
            'code', p.code,
            'title', p.title,
            'time', to_char(p.lunch_at at time zone 'America/Chicago', 'FMHH12:MI AM'),
            'badge', internal.status_badge(p.status)
        )
    );
end $$;

-- The footer on map pages: today's lunch, and the zoom buttons.
create or replace function internal.map_footer() returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<footer class="map-foot">{{{lunch_status}}}
    <menu class="buttons map-zoom" aria-label="Map zoom" hidden>
        <li><button class="outline icon" data-map-zoom="in" aria-label="Zoom in">{{{zoom_in}}}</button></li>
        <li><button class="outline icon" data-map-zoom="out" aria-label="Zoom out">{{{zoom_out}}}</button></li>
    </menu>
</footer>$html$,

        vals => jsonb_build_object(
            'lunch_status', internal.lunch_status(),
            'zoom_in', internal.icon('zoom-in'),
            'zoom_out', internal.icon('zoom-out')
        )
    )
$$;

-- A whole page. Pages with a map (home, search, a building, a place, a route) pass
-- the map's SVG: the map then fills the window, and the page's <main> (main_class:
-- panel, panel with-map, search-panel, or '' on home) sits over it, with the map's
-- footer (today's lunch, the zoom buttons) at the bottom. Other pages are an ordinary
-- container. q fills in the search box.
create or replace function internal.page(
    title text,
    body text,
    main_class text default 'container',
    map text default null,
    q text default null
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{{title}} · SkywayHero</title>
    <link rel="stylesheet" href="/static/oat.min.css">
    <link rel="stylesheet" href="/static/site.css">
    <script src="/static/htmx.min.js" defer></script>
    <script src="/static/htmx-ext-sse.js" defer></script>
    <script src="/static/oat.min.js" defer></script>
    <script src="/static/panzoom.min.js" defer></script>
    <script src="/static/app.js" defer></script>
</head>
<body class="{{body_class}}">
    <header data-topnav>
        <a class="unstyled" href="/"><strong>SkywayHero</strong></a>
        {{{search_box}}}
        <div class="who hstack gap-2">{{{whobox}}}</div>
    </header>
    {{{map}}}
    <main class="{{main_class}}">{{{body}}}</main>
    {{{footer}}}
</body>
</html>$html$,

        vals => jsonb_build_object(
            'title', title,
            'body_class', case when map is not null then 'map-page' else '' end,
            'search_box', internal.search_box(q),
            'whobox', internal.whobox(),
            'map',
                case when map is not null
                    then '<div class="map-full"><div class="mapwrap"><div class="map-view">' || map || '</div></div></div>'
                    else ''
                end,
            'main_class', main_class,
            'body', body,
            'footer',
                case when map is not null
                    then internal.map_footer()
                    else '<footer class="container align-center text-light mt-8 mb-8"><small>Minneapolis skyway guide. '
                        'Map and business data in this build are samples, not surveyed.</small></footer>'
                end
        )
    )
$$;

-- The close button at the top right of a panel over the map, back to the map.
create or replace function internal.panel_close(label text default 'Back to the map') returns text
language sql stable as $$
    select internal.tpl(
        template => '<a class="button ghost icon panel-close" href="/" aria-label="{{label}}">{{{icon}}}</a>',
        vals => jsonb_build_object('label', label, 'icon', internal.icon('close'))
    )
$$;

create or replace function internal.not_found(what text) returns text
language plpgsql as $$
begin
    perform internal.set_status(404);
    return internal.page(
        title => 'Not found',
        body => internal.tpl(
            template => $html$
<section class="card align-center">
    <h1>Not found</h1>
    <p>We couldn't find that {{what}}.</p>
    <p><a href="/">Back to the start</a></p>
</section>$html$,

            vals => jsonb_build_object('what', what)
        )
    );
end $$;

create or replace function internal.admins_only(what text) returns text
language plpgsql as $$
begin
    perform internal.set_status(403);
    return internal.page(
        title => 'Admins only',
        body => internal.tpl(
            template => $html$
<div class="row"><section class="card col-6 offset-3 align-center">
    <h1>Admins only</h1>
    <p>Only admins can {{what}}.</p>
</section></div>$html$,

            vals => jsonb_build_object('what', what)
        )
    );
end $$;

create or replace function internal.login_prompt(what text, next text) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<div class="row"><section class="card col-6 offset-3 align-center"><h1>Sign in to {{what}}</h1>
    <p>You need an account for this. It takes a few seconds.</p>
    <p class="hstack justify-center"><a class="button" href="/login?next={{next}}">Sign in</a>
        <a class="button outline" href="/signup?next={{next}}">Create an account</a></p></section></div>$html$,

        vals => jsonb_build_object('what', what, 'next', internal.urlencode(next))
    )
$$;
