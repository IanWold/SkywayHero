# Contributing to SkywayHero

How the code is organized and how to work on it. To get the app running first, see [Run it](README.md#run-it) in the README; for how changes reach production, see [Deploy on Railway](README.md#deploy-on-railway).

## Product principles

Every feature is weighed against two rules:

1. **As simple as possible.** Lots of features, or complicated ones, put people off. The lunch planner, for example, sticks to people's preferences, suggested places and voting, plus possibly adding a lunch to a calendar and recurring lunches.
2. **Low-touch.** The app can't ask or rely on people to interact with it constantly: they open it, get what they need and leave. So no live crowd-sourced data such as line lengths; yes to things like suggest-an-edit and landmark directions, which make a single visit enough.

The backlog is the repository's GitHub issues. Each feature issue has a "Keep it simple" section listing what is deliberately left out.

## What's where

| Feature | Pattern | Code |
|---|---|---|
| Pages and fragments, friendly URLs | `api` functions returning `api."text/html"` | `sql/api/`, `caddy/Caddyfile` |
| Accounts | bcrypt + JWT in an HttpOnly cookie, signed in SQL; a username, unique ignoring case, and several email addresses (`data.user_emails`); either the username or any of the addresses signs in, and mail goes to the primary address | `sql/api/auth/`, `sql/api/account/`, `sql/lib/auth.sql` |
| Permissions | Roles, column grants, row-level security | `sql/security/` |
| Place search | Generated `tsvector` + GIN, prefix matching, updates as you type; buildings too; six kinds of places (`internal.kinds()`) for Discover | `sql/components/places.sql`, `sql/lib/search.sql` |
| Walking routes | Dijkstra over skyway links between buildings and junctions, through buildings open now when it can, marking closed ones when it can't, and never over a skyway that's closed (`closed_until`); a step and a building's Connects to list look through junctions to the next building | `sql/lib/skyway.sql`, `sql/components/route.sql`, `sql/api/route/route.sql` |
| Skyway map | SVG drawn by SQL from building, junction and street coordinates; panned and zoomed in the browser by Panzoom, with markers and names kept the same size on screen and only the names that fit at that zoom shown; a closed skyway is dotted | `sql/components/map.sql`, `static/app.js`, `static/site.css` |
| Page layout | Oat (a small CSS and JS library) styles plain HTML, and its variables at the top of `site.css` give it the Lunch Club look (a neo-brutalist risograph zine, in light and dark); the map fills the window on map pages, with panels over it; your lunches, reviews and account share one narrow column under tabs (`internal.account_page`) | `sql/components/layout.sql`, `sql/components/account.sql`, `static/site.css` |
| Reviews | Row-level security; soft delete; ratings read model refreshed by pg_cron | `sql/api/review/`, `sql/components/reviews.sql` |
| Group lunch | Event sourcing (`data.events` → projections); the organizer picks the place on the Start form, everyone votes, or SkywayHero picks (`lunch_plans.choose_by`), and in the last two the organizer's Decide now goes with the most votes or the top place | `sql/lib/events.sql`, `sql/api/lunch/` |
| Lunch invites | By username (mailed to their primary address, which the plan doesn't show) or email address; the invite box suggests usernames as you type, the people you've had lunch with most recently first, fetched by htmx, and `app.js` fills the box from the list | `sql/api/lunch/invite.sql`, `sql/api/lunch/invite_matches.sql`, `static/app.js` |
| Fair suggestions | Walk time from every participant; rank the places that list everyone's dietary needs first, then those that suit everyone's cuisine and budget too, then the longest walk; the top three are marked, and a place that doesn't suit someone says what, never who | `sql/lib/lunch.sql`, `sql/components/lunch.sql` |
| Live updates | Trigger → pg_net → Mercure → SSE → htmx refetch | `sql/lib/realtime.sql`, `sql/api/lunch/lunch.sql` |
| Email (welcome, invites, decisions) | Transactional outbox drained by pg_cron every 10 s | `sql/lib/mail.sql`, `sql/jobs/schedule.sql` |
| Double-submit safety | Idempotency key in the form | `sql/api/lunch/create.sql` |
| Concurrent edits | `version` column, conflict message | `sql/api/lunch/update.sql`, `sql/api/business/save.sql` |
| Change history | Generic audit trigger | `sql/lib/audit.sql` |
| Suggested edits | Signed-in people report what's wrong with a place, a building, a skyway or a review (`/suggest`); admins apply the change (close a place, close or reopen a skyway, remove a review), make it by hand and mark it done, or reject it | `sql/api/suggestion/`, `sql/lib/suggestions.sql`, `sql/components/suggestions.sql` |
| Telemetry | Usage counts from the tables that already record activity; calls and timing per endpoint from `pg_stat_statements`, saved hourly by pg_cron; Caddy's access log as JSON, without IPs or headers; statements over 500 ms logged, without their parameters | `sql/lib/telemetry.sql`, `sql/api/stats/`, `caddy/Caddyfile` |
| Admin | A landing page linking the admin pages (`/admin`, in the account menu for admins); suggested edits (`/admin/suggestions`); add, edit and close places, with their price ($ to $$$) and dietary options (`/admin/places/new`); usage and endpoint stats (`/admin/stats`) | `sql/api/admin/`, `sql/api/business/`, `sql/api/stats/` |
| Health check | `/health` answers 200 once the database has migrated since it started, and 503 before that or after a failed migrate: the end of `sql/code.sql` stamps `private.health` inside migrate's transaction. The database's Compose healthcheck runs it, so `docker compose up --wait` waits for the deploy's SQL | `sql/api/health/health.sql`, `sql/code.sql`, `docker-compose.yml` |
| Error pages | PostgREST's errors are JSON: Caddy gives a page load a static page instead (Not found, Something went wrong, or Back in a moment while the database restarts), and a failed htmx request gets a short toast | `static/errors/`, `caddy/Caddyfile`, `static/app.js` |

## Layout

```
.
├── .github/workflows/checks.yml  CI for pull requests (see Testing)
├── docker-compose.yml            db, postgrest, caddy (Mercure), mailpit: the images as they are
├── docker-compose.override.yml   development: bind-mounts sql/, the db scripts, caddy/ and static/
├── db/Dockerfile                 postgres:17 + pg_net + pg_cron + plpgsql_check + sql/ (built from the repo root)
├── caddy/
│   ├── Dockerfile                Caddy with Mercure + Caddyfile + static/
│   └── Caddyfile                 site, friendly URLs, Mercure hub, 401 → /login, error pages
├── sql/
│   ├── migrations/               tables, indexes, roles: numbered, each applied once
│   ├── code.sql                  everything else, re-created on every migrate, in load order
│   ├── views/                    plain views over the tables
│   ├── lib/                      utilities: escaping, HTTP, auth, routing, events, email, audit
│   ├── components/               HTML pieces shared by endpoints: layout, forms, map, cards
│   ├── api/                      endpoints, a folder per resource: api/lunch/vote.sql is /rpc/lunch_vote
│   ├── security/                 row-level security policies, grants
│   ├── jobs/                     pg_cron schedule
│   └── seed/                     sample data
├── scripts/
│   ├── setup                     write .env with fresh secrets
│   ├── apply                     bring the running database up to date (or reload a few files)
│   ├── new-migration             create the next numbered migration file
│   ├── psql, reset               a psql shell; start over
│   ├── migrate.sh                in the db container: pending migrations + code.sql, one transaction
│   ├── initdb.sh                 in the db container: first start (migrate, secrets, sample data)
│   └── db-start.sh               in the db container: starts Postgres, then migrates
├── static/                       htmx + SSE extension, Oat, Panzoom, app.js (toasts, the map), site.css, fonts/, errors/
└── tests/                        Playwright tests, one file per feature (see Testing)
```

Everything in `lib/` and `components/` lives in the `internal` schema, which isn't exposed over HTTP. Only `api/` functions are endpoints.

## Everyday work

The database has two kinds of SQL. **Migrations** (`sql/migrations/`) change tables and run once each, in order; `private.schema_migrations` records which have run, with a checksum. **Code** (everything `sql/code.sql` includes: views, functions, triggers, policies, grants, jobs) is re-created on every run. `scripts/migrate.sh` applies pending migrations and then all of the code in one transaction, so a deploy either lands completely or rolls back. It runs every time the database starts and from `scripts/apply`.

- **Change an endpoint or helper:** edit the file, then `scripts/apply sql/api/place/place.sql` to reload just that file (plus the grants, and PostgREST's schema cache). `scripts/apply` with no arguments runs the full migrate. Either way it then checks every plpgsql function (see Testing).
- **Add an endpoint:** for `/rpc/<resource>_<action>`, create `sql/api/<resource>/<action>.sql` with `create or replace function api.<resource>_<action>(...) returns api."text/html"` (a page named after its resource, like `api.lunch`, is `sql/api/lunch/lunch.sql`). Add an `\ir` line for it to `sql/code.sql` and apply it. `scripts/apply` warns about any file `code.sql` doesn't include. Only signed-in people can call it until you add its name to the list of endpoints anyone can call in `sql/security/grants.sql`. For a friendly URL, add a `rewrite` in `caddy/Caddyfile`.
- **Change tables:** `scripts/new-migration add cuisine to businesses` creates `sql/migrations/0002_add_cuisine_to_businesses.sql`. Write the `alter table` (and any data fix) there, then run `scripts/apply`. Never edit a migration that has run anywhere: migrate refuses, and a fix goes in a new migration. Views and row-level security policies are dropped before migrations run and re-created after, so a migration can change any column they use. Migrations run inside a transaction, so `create index concurrently` isn't available. Keep `sql/` in git: with the data, logic and templates all in Postgres, `pg_dump` is a full backup and `sql/` is the source.
- **psql:** `scripts/psql`, or `scripts/psql -c "select * from data.outbox order by id desc limit 5"`
- **Make someone an admin:** `scripts/psql -c "update data.users set is_admin = true where username = 'you'"`
- **Start over with fresh sample data:** `scripts/reset --yes` (set `SEED=false` in `.env` for an empty database)
- **Rebuild lunch projections from events:** `scripts/psql -c "select internal.rebuild_lunch_projections()"`

How pages are written, like components in JSX: an endpoint runs the queries, and functions in `sql/components/` draw the pieces. Every piece of markup is a template filled in by `internal.tpl(template, jsonb_build_object('name', value, …))`: `{{name}}` is the value escaped, `{{{name}}}` the value as it is, for markup another template made (a parameter ending in `_html` holds markup). A null value is an empty string, and a name missing from the object is an error when the template is filled in, so a typo breaks the page instead of leaving a blank. Write a template as `$html$ … $html$` with one element per line; line breaks between tags don't show inside flex and grid containers (`hstack`, `vstack`, `.places`) or between blocks, but between two inline elements one shows as a space. For an optional element, pick the template with `case when x is not null then internal.tpl(…) else '' end`. Call a component that takes more than a few arguments by name (`internal.place_card(slug => b.slug, name => b.name, …)`), which works even where a plpgsql parameter or variable has the same name. `api.lunch_body` and `sql/components/lunch.sql` are the fullest example.

Helpers worth knowing when writing pages: `internal.page()` wraps a fragment in the layout; give it a `map` (`internal.map_svg()`) for a page over the map, and a `main_class` (`panel`, `panel with-map` or `search-panel`). `internal.icon()`, `internal.avatar()` and `internal.avatars()` draw icons and people, and `internal.alert()` an error in a form. `internal.badge()`, `internal.option()` (one option in a select menu) and `internal.plural()` (the word for a count) cover small pieces many pages need, `internal.hx_vals()` makes the JSON for `hx-vals='{{{vals}}}'`, and `internal.place_details()` is the "Pho · $$ · IDS Center" line under a place's name. The markup follows [Oat's components](https://oat.ink/components/), and `static/site.css` covers what Oat doesn't. `internal.flash()` shows a toast, and `internal.reject()` shows an error toast without swapping anything. `internal.redirect()` sends `HX-Redirect`.

## Code style

How the SQL is laid out; `sql/components/route.sql` and `sql/api/place/places.sql` are good examples. Some of it is judgment, not rule: where blank lines help, whether a long HTML tag stays on one line, and when a line is too long, at roughly 120 characters. String literals and `over (…)` clauses aren't split, however long.

- **Indent four spaces,** in SQL, in the HTML inside templates, and in JavaScript (`static/app.js`, `tests/`).
- **A call that fits on one line stays on one line,** with its arguments in order: `internal.place_results_html(q, category, sort)`.
- **A call that doesn't fit gets one argument per line,** each one named (`template => …`) and indented one level, with the closing parenthesis on a line of its own, level with the line that opened the call. Built-ins whose parameters have no names (`jsonb_build_object`, `concat_ws`, `coalesce`) and aggregates (`string_agg`) take their arguments in order, and an aggregate's `order by` gets a line of its own, like an argument.
- **`=>` names an argument; `:=` assigns,** or gives a `declare`d variable its first value. Postgres also accepts `:=` for naming an argument, but don't use it.
- **A `jsonb_build_object` that doesn't fit** gets one key and value per line.
- **A value that takes several lines** opens on its key's or name's line when it starts with a call or a subquery (`'links', coalesce(`, `vals => jsonb_build_object(`), and its `)` lines up with that line. Any other value, such as a `case`, goes on the lines after its key or name, indented one level.
- **A function signature that doesn't fit** gets one parameter per line, indented, then `)` alone at the start of a line, and `returns …` and `language …` on lines of their own. When only `returns` doesn't fit, it moves to the next line.
- **Nothing is lined up in columns,** except the types in `declare` and tables of literal data.
- **A long expression** breaks before an operator (`||`, `and`, `or`), and each continuation line is indented one level deeper than the line the expression starts on.
- **plpgsql:** `declare`, `begin` and `end $$;` at column 0, statements indented one level, and each nested block (`if`, `loop`, `exception`) one level more. In `declare`, one variable per line, with the types lined up.
- **Queries:** `select`, `into`, `from`, `where`, `group by`, `order by` and the other clauses start in the same column, and each `join` is indented one level under its `from`. A select list that doesn't fit puts `select` on a line of its own and one column per line under it, indented; a list of one column stays on the `select` line, however many lines it takes (`select internal.page(`). Conditions that don't fit after `where` (or a join's `on`) go one per line, each `and …` or `or …` one level in.
- **`insert`, `update` and `delete`** follow the same shape: `insert into t (…)`, `values`, `on conflict`, `set`, `from`, `where` and `returning` start in the same column, and a column, value or `set` list that doesn't fit gets one item per line, like arguments.
- **CTEs:** `with first as (`, its query indented one level, and `),` on a line of its own. Each later CTE's name starts in the same column as `with`. Leave a blank line between CTEs and before the main query.
- **A subquery that doesn't fit:** `(` at the end of the line, the query indented one level, and `) alias` on a line of its own.
- **A `case` that doesn't fit on one line:** with one `when`, write `case when <condition>`, then `then …` and `else …` on lines of their own one level in, and `end` level with `case`. With several, `case` goes on a line of its own, then each `when … then …` one level in (`then` moves to the next line, one level further in, only when the branch doesn't fit), then `else …` and `end`.
- **A template's HTML starts at column 0,** however deeply the call is nested, and indents four spaces inside. Whether it starts right after `$html$` or on the next line, and likewise for the closing `$html$`, depends on whether that line break belongs in the page (between inline elements it shows as a space), not on style.

## Testing

- **`scripts/apply`:** after loading the code, it reads every plpgsql function with [plpgsql_check](https://github.com/okbob/plpgsql_check) without running it, and prints a `warning:` line for each problem: a misspelt column or table, an ambiguous name, a call that matches no function, an unused variable, a value of the wrong type. Line numbers count from the function's opening `$$`. Fix them all: CI fails on any. It leaves out "marked as STABLE, but expression is VOLATILE", since pages are `stable` and still set response headers. The extension is created in a transaction that's rolled back, so it's only ever in the image, never in a database. With an image from before it was added, `scripts/apply` says so: `docker compose up -d --build db`.
- **`tests/`:** Playwright tests that use the running app from outside, in browsers or over HTTP, as people do. There are no unit tests: the logic and the HTML are in SQL, and a test that called a function directly would check how it's written rather than what it does. Each file covers a feature (`search`, `places`, `routes`, `accounts`, `reviews`, `lunch`, `suggestions`, `admin`, `errors`), and `pages.spec.js` runs first: it follows every link from the home page, signed out and as Alice, and fails on any page that doesn't load, so a new page is checked without being listed anywhere. The lunch tests open two or three browsers at once, for live updates. A test fails on any error in the browser's console, and reads email from Mailpit. When you add or change a feature, add or change its test.
  - **Run them** against the stack with the sample data: set up once with `cd tests && npm install && npx playwright install chromium`, then `npm test`. `npx playwright test lunch` runs the files whose names match, and `--no-deps` skips the crawl. A failure keeps a trace of every step: `npx playwright show-trace test-results/<test>/trace.zip`.
  - **Write them** with the helpers in `tests/fixtures.js`: `newPerson()` signs up someone new in a browser of their own, `admin` is Alice, `mail()` waits for an email, and `startLunch()` and `addPlace()` set up what a test needs. Tests read the sample data (buildings, routes, places) but make whatever they change, so they can run side by side, and again without `scripts/reset`; a change to something shared (a skyway) goes back at the end.
  - **Screenshots:** `npm run shots` saves the main pages, desktop and phone, to `tests/shots/`. They check nothing; they're for looking at.
- **The images alone:** `docker-compose.override.yml` mounts this folder's `sql/`, database scripts, Caddyfile and `static/` over the images' copies, for development. CI leaves it out, to run the images as Railway does. After changing the Dockerfiles, `scripts/db-start.sh`, `scripts/initdb.sh`, `scripts/migrate.sh` or the Compose files, do the same: `export COMPOSE_FILE=docker-compose.yml`, then `scripts/reset --yes` and the tests (and `unset COMPOSE_FILE` and `scripts/reset --yes` to go back).
- **Restructuring SQL** without meaning to change behaviour: save `docker compose exec -T db pg_dump -U postgres -s --no-owner postgres` before, run `scripts/reset --yes`, dump again and diff. The dumps should match, except after reformatting: function bodies are stored as written, so every reformatted one shows up, and the tests are the check instead.

**CI** (`.github/workflows/checks.yml`) runs on every pull request, in two parallel jobs, both on the images alone:

- The stack on a fresh database (all the code run a second time, as every deploy does, with no file missing from `sql/code.sql` and nothing for plpgsql_check to report), then the tests. When they fail, the report and traces are uploaded with the run.
- An upgrade: the base branch's stack and sample data, then this branch deployed over it as a push to `main` deploys on Railway (new images, and the database migrates as it restarts; `--wait` fails if it doesn't), then the crawl (`pages.spec.js`) on the upgraded data. The other tests expect this branch's sample data, which only a fresh database has. The job also checks that no migration that has run was edited, renamed or deleted.

## Design decisions

- **No app server.** PostgreSQL holds the data, the logic and the HTML; PostgREST and Caddy only move HTTP in and out.
- **The skyway is a graph of buildings and junctions.** A junction is a spot that isn't a building: where a building opens onto a tunnel or skyway partway along it, or where two of them meet (`data.junctions`). Buildings and junctions share one id space (`data.skyway_nodes`, filled by a trigger), so a link joins either and the route finder treats them alike. A junction has no name, hours, page or marker, and is always open, so a route can pass a closed building's door. Model a building that opens onto a tunnel as a link to a junction on it, not as links to every building along the tunnel.
- **A skyway report is about what people see:** the skyway from one building to another, as a building's Connects to list shows it. Closing or reopening it applies to every link on that walk, so closing one that runs through junctions also closes the buildings' doors onto it. `closed_until` is the day it reopens ('infinity' until further notice), and the route finder skips it before then, for lunches too.
- **Lunch plans are event-sourced.** Commands append to `data.events`, a trigger keeps the `data.lunch_*` tables current, and the activity feed reads the events. `internal.rebuild_lunch_projections()` rebuilds the tables from the events.
- **Dietary needs are private.** They're set once on the account (`data.users.diets`), and the web roles can't read them. `internal.lunch_suggestions` and `internal.plan_needs` run as the owner and say only what the group needs and what a place doesn't list, never whose needs they are; what someone is in the mood for and their budget, set per plan, aren't shown to the others either, or in the Activity list. The checkboxes for diets each have their own name, because PostgREST keeps only the last value of a form field sent more than once.
- **Render on write, refetch on change.** A command returns the updated fragment to the person who acted. Everyone else gets an SSE event that only says "changed" and refetches through PostgREST, so permissions still apply. Topics are plan ids (`lunch/<id>`), not share codes, so a topic name gives nothing away. The refetch replaces the whole plan, so `static/app.js` drops it while someone is typing in the plan (the details form, the invite box); a new text box in the plan needs adding there.
- **Numbered migrations for tables, everything else re-created, in one transaction.** `scripts/migrate.sh` is hand-written because migration tools run each migration in its own transaction and don't handle re-created code. Views and policies are dropped before migrations so a migration can change any column.
- **The database migrates itself on start,** so on Railway a push is a deploy and nobody has to run anything. `/health` says whether it has: it's 503 until a migrate commits, so Compose, Railway and an uptime monitor all check the same thing, and a failed migrate doesn't go unnoticed.
- **One file per endpoint, named after its URL:** `/rpc/lunch_vote` is `sql/api/lunch/vote.sql`.
- **Cross-cutting HTTP lives in Caddy:** friendly URLs, the session cookie → `Authorization` header, `Accept: text/html`, 401 → sign-in, and error pages instead of PostgREST's JSON. No endpoint can forget them.
- **One database.** Read replicas (GETs to replicas, commands to the primary, routed by Caddy) were built and then removed until there's load that needs them; `git log -- docker-compose.replicas.yml` finds them. Pages are `stable` and read-only, so they would run on a replica as they are.
- **Error pages are static files** (`static/errors/`), so they show while the database or PostgREST is down. A failed htmx request keeps PostgREST's JSON, and `static/app.js` shows its message only on `localhost`; elsewhere the toast says "Something went wrong. Try again." and the details are in the database's log.
- **Sessions are JWTs signed in SQL** with pgcrypto's `hmac()` (`internal.jwt_sign`; pgjwt isn't in the image), kept in an HttpOnly cookie.

## Pitfalls

Things that cost time while building this, with PostgreSQL 17, PostgREST 16.6, Mercure 1.1.6 on Caddy 2.11 and pg_net 0.20.5.

**SQL**
- A `language sql` function is checked against what it references when it is created; plpgsql isn't. That is why `sql/code.sql` loads views and `lib/` before `components/` and `api/`. `scripts/apply` checks the plpgsql with plpgsql_check instead.
- In `format()`, a literal `%` must be written `%%`. It's left for SQL, headers and other text that isn't HTML; it also prints a boolean as `t` or `f`, where a template's `jsonb` value gives `true` or `false`.
- `jsonb_build_object` writes a timestamp in JSON's ISO form, not the way Postgres prints it, so format dates with `to_char` before they go in a template.
- Declare SQL components `stable`, not `immutable`. They call `jsonb_build_object`, which is `stable`, and Postgres only inlines a function into its caller when it calls nothing more volatile than itself; one that isn't inlined costs several microseconds a call, which adds up in lists.
- The string `'$$'` inside a `$$`-quoted function body ends the body. Use another tag, `$fn$ … $fn$`, as `sql/api/business/edit.sql` does.
- In plpgsql, parameters and variables shadow column names. Qualify parameters with the function name (`place.slug`) and avoid variable names such as `rows` or `name`. `scripts/apply` reports a name that's ambiguous.
- A `select *` view keeps the column list it had when it was created, which is why views are re-created on every migrate.
- While migrations run, the views in `data` don't exist (they're dropped first), and on a fresh database neither do the functions and triggers in `sql/code.sql`. So a trigger that may fire during a migration reads the tables, as `internal.link_fill` does, and a migration that adds buildings, junctions or skyway links does what their triggers would: makes the `data.skyway_nodes` row, puts a link's lower id first and fills in its walk time.
- `scripts/migrate.sh` re-creates functions but never drops them. A function you remove stays in the database (an endpoint stays reachable), and `create or replace` with different parameters makes a second function beside the old one, so calls become ambiguous. Drop the old one in a migration, as `sql/migrations/0002_redesign_kinds_of_places.sql` does.
- JIT compilation can cost seconds when the planner badly overestimates rows, as with nested `generate_series` calls. Turn it off for that function with `set jit = off`. A function's cost counts too: at the default (100), `internal.tpl` made the map's query look expensive enough for JIT, so it is declared `cost 10`.

**PostgREST**
- Form fields and query parameters must match the function's parameter names exactly; an extra or missing one is a 404 ("function not found"). htmx sends the enclosing form's fields with every non-GET request, so a button that posts to a different function must sit outside the form (like "Delete my review").
- Form values arrive as text. An empty field for an `int` parameter is an error, so optional numbers are `text` parameters read with `nullif(x, '')::int`.
- Don't name function parameters after reserved query parameters (`select`, `order`, `limit`, `offset` and the like). `from` and `to` are awkward in SQL, hence `start` and `dest` in `api.route`.
- GET runs in a read-only transaction: page functions are `stable` and never write; commands are POST.
- `Accept: */*`, which htmx sends, gets JSON back. Caddy forces `Accept: text/html` on `/rpc/*`, so an endpoint that returns anything else (an `.ics` file, say) needs an exception.
- Calling a members-only function anonymously (any not listed in `sql/security/grants.sql` as one anyone can call) is a 401, which Caddy turns into a redirect to sign-in. A signed-in caller without permission gets a 403.
- The session token's `sub` claim is a string (`internal.start_session`), as the JWT spec requires; keep it that way.

**htmx**
- Send one `HX-Trigger` header per response, with ASCII text (it's a header value). `internal.flash()` does this.
- `internal.reject()` adds `HX-Reswap: none` so that an error toast doesn't wipe the element the request was going to replace.

**Mercure and pg_net**
- Publisher tokens must be RFC 9068 access tokens: header `typ: at+jwt`; claims `iss` (the issuer in the Caddyfile), `aud` (the exact hub URL Postgres calls), `exp`, and topic grants in `authorization_details`. The older `mercure.publish` claim and the `publisher_jwt` directive only work in compatibility mode. `internal.mercure_token()` makes a fresh token for each publish.
- Browsers subscribe with `?match=<topic>`; `?topic=` is rejected.
- The hub snippet is imported into two site blocks, so it needs a `name`. Handlers with the same name share one hub.
- Mercure sends a heartbeat comment every 40 seconds.
- Mercure only accepts form-encoded publishes and `net.http_post` only sends JSON, so `internal.publish` inserts into `net.http_request_queue` directly. That needs `select net.wake()` afterwards, or the worker never sends the request.
- pg_net grants its schema to PUBLIC, including queued requests and their Authorization headers. `sql/migrations/0001_initial.sql` revokes that.

**Caddy**
- `handle` blocks run before `route` blocks, so the Mercure hub is in a `handle`; in a `route`, the catch-all 404 would hide it.
- The cookie → `Authorization` copy only applies to `/rpc/*`. On the hub's path, Mercure would try to validate the session token as a subscriber token and refuse the connection.
- Don't compress the SSE path (`@compress not path /.well-known/mercure*`).
- `caddy validate` inside the running container fails on the Mercure hub, whose database the running Caddy holds open. Check a Caddyfile change with `caddy adapt` instead, then `caddy reload`.
- Caddy catches PostgREST's errors by their JSON `Content-Type`, not by status alone: an endpoint's own Not found (`internal.not_found()`) and Admins only pages are HTML with a 404 or 403, and must pass through.
- In `handle_response`, `copy_response` already sends the upstream's headers; adding `copy_response_headers` sends them twice.

**Docker and Compose**
- The postgres image stops containers with SIGINT (fast shutdown). `scripts/db-start.sh` turns SIGTERM into SIGINT too: a SIGTERM (smart shutdown) waits for PostgREST's pooled connections to close and ends up killed.
- The db image's entrypoint is `db-start`. Any command other than `postgres` goes straight to the official entrypoint without migrating.
- `pg_stat_statements` only collects when it's in `shared_preload_libraries`, which Postgres reads at start. After changing the flags in `db/Dockerfile`, rebuild and restart the database: `docker compose up -d --build db`.
- CI runs `docker-compose.yml` without the override, so a file the images don't copy in works locally and fails there. Add it to the Dockerfile.
- `api.health()` sets a 503 status instead of raising an error: the database's healthcheck runs it every 2 seconds, and each error would log three lines.
- pg_cron logs two lines for every run of every job unless `cron.log_statement` is off, and with the email job every 10 seconds they buried everything else in the database's log, `migrate FAILED` included. It's off in `db/Dockerfile`; a failing job's error is still logged by the job's own session. Runs are still recorded in `cron.job_run_details`, which pg_cron never empties, so `sql/jobs/schedule.sql` purges runs older than a week.

**Tests (Playwright)**
- `getByLabel` and `getByRole({ name })` match part of a name, and the map's building links have names too: `getByLabel('To')` finds Rand Tower. Use `exact: true`, or a role and a pattern: `getByRole('combobox', { name: /^To/ })`.
- A select's name includes the text of its selected option, so `exact: true` doesn't find it by its label.
- The browser logs every 4xx and 5xx response as a console error, and htmx logs its own. A test that expects one says so: `consoleErrors.allow(/status of 404/)`.
- To check that a live update didn't wipe what someone typed, wait for the refetch (`liveUpdate()` in `lunch.spec.js`): `static/app.js` drops the swap, not the request, so there's nothing on the page to wait for.

## Deploy on Railway

Railway runs each container as its own service. It doesn't run `docker-compose.yml`, and it terminates HTTPS at its edge. The images carry everything they need (`db/Dockerfile` copies in `sql/`; `caddy/Dockerfile` copies in the Caddyfile and `static/`). The database migrates every time it starts, so pushing to GitHub redeploys the database and new migrations and code go live. Mailpit is replaced by Resend.

1. **Shared variables.** Push the repo to GitHub and create a Railway project. In Project Settings → Shared Variables, add `JWT_SECRET`, `AUTHENTICATOR_PASSWORD`, `MERCURE_PUBLISHER_JWT_KEY` and `MERCURE_SUBSCRIBER_JWT_KEY`, each a long random value (`openssl rand -hex 32`).
2. **Create three empty services** from the GitHub repo or an image, named exactly `db`, `postgrest` and `caddy`, so the references below resolve. Set every variable before the database's first deploy: it copies them into `private.secrets` only when the volume is new.
3. **`db`**: source is the GitHub repo. Add a volume mounted at `/var/lib/postgresql/data`; don't add a public domain. Variables:
   ```
   RAILWAY_DOCKERFILE_PATH=db/Dockerfile
   PGDATA=/var/lib/postgresql/data/pgdata
   POSTGRES_PASSWORD=<random>
   AUTHENTICATOR_PASSWORD=${{shared.AUTHENTICATOR_PASSWORD}}
   JWT_SECRET=${{shared.JWT_SECRET}}
   MERCURE_PUBLISHER_JWT_KEY=${{shared.MERCURE_PUBLISHER_JWT_KEY}}
   MERCURE_URL=http://${{caddy.RAILWAY_PRIVATE_DOMAIN}}:8080/.well-known/mercure
   APP_ORIGIN=https://${{caddy.RAILWAY_PUBLIC_DOMAIN}}
   MAIL_PROVIDER=resend
   MAIL_FROM=lunch@<a domain verified in Resend>
   RESEND_API_KEY=<from Resend>
   SEED=true
   ```
   `PGDATA` is a subfolder because a fresh volume contains `lost+found`, and Postgres won't start a new database in a folder that isn't empty. `SEED=true` loads the demo data; use `false` for a real launch.
4. **`postgrest`**: source is the Docker image `postgrest/postgrest:v16.6`. No public domain. Variables:
   ```
   PGRST_DB_URI=postgres://authenticator:${{shared.AUTHENTICATOR_PASSWORD}}@${{db.RAILWAY_PRIVATE_DOMAIN}}:5432/postgres
   PGRST_DB_SCHEMAS=api
   PGRST_DB_ANON_ROLE=web_anon
   PGRST_JWT_SECRET=${{shared.JWT_SECRET}}
   PGRST_DB_CHANNEL_ENABLED=true
   PGRST_ADMIN_SERVER_PORT=3001
   PGRST_OPENAPI_MODE=disabled
   PGRST_SERVER_HOST=*6
   ```
5. **`caddy`**: source is the GitHub repo. Variables:
   ```
   RAILWAY_DOCKERFILE_PATH=caddy/Dockerfile
   SITE_ADDRESS=:8080
   PORT=8080
   POSTGREST_UPSTREAM=${{postgrest.RAILWAY_PRIVATE_DOMAIN}}:3000
   MERCURE_PUBLISHER_JWT_KEY=${{shared.MERCURE_PUBLISHER_JWT_KEY}}
   MERCURE_SUBSCRIBER_JWT_KEY=${{shared.MERCURE_SUBSCRIBER_JWT_KEY}}
   ```
   Under Settings → Networking, generate a domain for port 8080, or add your own domain. `SITE_ADDRESS=:8080` means plain HTTP; Railway's edge does HTTPS. Under Settings → Deploy, set the Healthcheck Path to `/health`: a new Caddy then only takes traffic once it reaches PostgREST and a migrated database. So a Caddy deploy that comes with a database deploy waits for the migrate (Railway gives up after 5 minutes), and while a migrate has failed, no Caddy deploy goes live.
6. **Watch paths**, so a push redeploys only what changed: `db` gets `/db/**`, `/sql/**`, `/scripts/initdb.sh`, `/scripts/migrate.sh` and `/scripts/db-start.sh`. `caddy` gets `/caddy/**` and `/static/**`.
7. **Deploy** `db` first, then `postgrest` and `caddy`. `https://<your domain>/health` says `ok` once everything is up.
8. **Uptime monitor:** Railway checks `/health` only while a deploy starts. Point an uptime monitor at it to hear when the site goes down or a migrate fails later.

After launch:

- **SQL changes** (migrations and code): push. The database restarts and migrates, and PostgREST picks up the new functions. If a migration fails, the database keeps the previous schema and code and logs `migrate FAILED`, and `/health` answers 503 until a migrate succeeds, so the uptime monitor tells you.
- **Secrets:** changing a variable doesn't update the copy in `private.secrets`; update the row too (`railway ssh --service db`, then `psql -U postgres`).
- **Live updates:** Railway closes SSE connections after 15 minutes. Mercure sends a heartbeat every 40 seconds, which avoids the 5-minute idle cutoff. The browser reconnects by itself.
- **Private networking:** Postgres, PostgREST (`*6`) and Caddy all listen on IPv6 as well as IPv4. That covers Railway environments created before October 2025, which are IPv6-only.
- **Email:** without a working Resend key, the outbox retries each message 5 times and gives up. The rest of the app is unaffected.
- **Errors:** a page load that fails shows a plain page from `static/errors/`, and a failed htmx request a "Something went wrong. Try again." toast. The database's message is in the `db` service's log; the toast shows it only on `localhost`.
- **Telemetry:** usage and endpoint stats are at `/admin/stats` for admins (see "Make someone an admin" under Everyday work). Each service's logs hold Caddy's access log, one JSON line per request without IPs or headers, and the database's errors and statements slower than 500 ms. For downtime, the uptime monitor on `/health` (Deploy step 8) goes through Caddy, PostgREST and Postgres.
- **Elsewhere** (a VPS with Docker): set `SITE_ADDRESS` and `APP_ORIGIN` in `.env` to your domain and run the compose file. Caddy gets certificates itself.

What a push looks like: Railway rebuilds only the services whose watch paths changed. `postgrest` never redeploys on a push, since it runs a public image. If a build fails, nothing changes.

- **`db`:** Railway won't run two containers on one volume, so there's a short outage. The old container gets a fast shutdown and PostgREST answers 503 while it reconnects, which visitors see as a "Back in a moment" page. The new container starts Postgres and migrates; schema and code switch together at commit, and requests that touch the tables wait on the migration's locks for that moment.
- **`caddy`:** no volume, so a normal handoff. Open SSE connections reconnect to the new container. An event published during the switch can be missed, so a lunch page may stay stale until its next change.
- **Both in one push:** they deploy in parallel, in no particular order. A new Caddy route to a new endpoint can 404 until the database has migrated.
- **Rolling back** a deploy brings back the old code but not the old schema, because there are no down migrations. That's safe when migrations only add things: add first, and remove in a later deploy once nothing uses the old thing.
- **Why the dashboard and not config files:** Railway's per-service `railway.toml`/`railway.json` is deprecated (read until 2027-01-01), and its replacement, `.railway/railway.ts`, has no documented Dockerfile-path setting yet.

## Sample data

`sql/seed/sample.sql` is development data. The buildings are real downtown buildings, but **their coordinates come from an approximate street grid and the skyway links are a sketch**. It includes the tunnel from the Federal Courthouse to the Haaf garage, which City Hall and the Grain Exchange open onto at junctions, so the tests cover a junction. The streets are drawn on the same grid. Skyway hours are invented. The two landmarks (the Crystal Court and the City Hall rotunda) are real; **the businesses and people are fictional.** Replace them with surveyed data before trusting a route.
