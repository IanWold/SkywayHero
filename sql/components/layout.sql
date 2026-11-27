-- The page layout and page-level pieces.

create or replace function internal.navlinks(active text) returns text
language sql immutable as $$
  select string_agg(format('<a href="%s"%s>%s</a>', href,
                      case when key = active then ' aria-current="page"' else '' end, label),
                    '' order by ord)
    from (values (1, 'places', '/places', 'Places'),
                 (2, 'buildings', '/buildings', 'Buildings'),
                 (3, 'route', '/route', 'Route'),
                 (4, 'lunch', '/lunch', 'Lunch')) v(ord, key, href, label)
$$;

create or replace function internal.whobox() returns text
language sql stable as $$
  select coalesce(
    (select format('<a href="/account" class="me">%s</a><button class="linklike" hx-post="/rpc/logout">Sign out</button>',
                   internal.h(u.display_name))
       from data.users u where u.id = internal.uid()),
    '<a href="/login">Sign in</a><a class="button small" href="/signup">Join</a>')
$$;

create or replace function internal.page(title text, body text, active text default '') returns text
language sql stable as $$
  select format($html$<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>%1$s · SkywayHero</title>
  <link rel="stylesheet" href="/static/site.css">
  <script src="/static/htmx.min.js" defer></script>
  <script src="/static/htmx-ext-sse.js" defer></script>
  <script src="/static/app.js" defer></script>
</head>
<body>
  <header class="topbar">
    <a class="brand" href="/"><span class="brand-mark" aria-hidden="true"></span>SkywayHero</a>
    <nav class="mainnav">%2$s</nav>
    <div class="who">%3$s</div>
  </header>
  <main>%4$s</main>
  <footer class="foot">Minneapolis skyway guide. Map and business data in this build are samples, not surveyed.</footer>
  <div id="toasts" aria-live="polite"></div>
</body>
</html>$html$,
    internal.h(title), internal.navlinks(active), internal.whobox(), body)
$$;

-- Full page for a normal request, just the fragment for an htmx request.
create or replace function internal.respond(title text, body text, active text default '') returns text
language sql stable as $$
  select case when internal.is_htmx() then body else internal.page(title, body, active) end
$$;

create or replace function internal.not_found(what text) returns text
language plpgsql as $$
begin
  perform internal.set_status(404);
  return internal.page('Not found', format(
    '<section class="card center"><h1>Not found</h1><p>We couldn''t find that %s.</p><p><a href="/">Back to the start</a></p></section>',
    internal.h(what)));
end $$;

create or replace function internal.login_prompt(what text, next text) returns text
language sql immutable as $$
  select format(
    '<section class="card center narrow"><h1>Sign in to %1$s</h1>
       <p>You need an account for this. It takes a few seconds.</p>
       <p class="actions"><a class="button" href="/login?next=%2$s">Sign in</a>
       <a class="button ghost" href="/signup?next=%2$s">Create an account</a></p></section>',
    internal.h(what), internal.urlencode(next))
$$;
