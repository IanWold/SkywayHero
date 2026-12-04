# Notes for AI agents

SkywayHero is a guide to the Minneapolis skyway (buildings, places, walking routes) whose main use is planning lunch with coworkers. It's built on PostgreSQL + PostgREST + htmx with Caddy and Mercure: the database holds the data, the logic and the HTML.

Read these first:

- [README.md](README.md): what the app is and how to run it.
- [CONTRIBUTING.md](CONTRIBUTING.md): product principles, code map, everyday workflow, testing, design decisions, pitfalls, and deploying on Railway. The Pitfalls section will save you time.
- The GitHub issues: the backlog. Each feature issue has a "Keep it simple" section saying what is out of scope.

## Rules

- **Follow the product principles** (CONTRIBUTING.md): as simple as possible, and low-touch. Build the smallest version of a feature; don't add options, settings or extra screens an issue didn't ask for.
- **Table changes only through a new migration:** `scripts/new-migration <description>`, then `scripts/apply`. Never edit a migration that has run anywhere; `scripts/migrate.sh` refuses.
- **Everything else is re-created code:** add every new SQL file to `sql/code.sql`, keeping its order (views, `lib/`, `components/`, `api/`, `security/`, `jobs/`). New endpoints follow the file naming rule in CONTRIBUTING.md.
- **Make markup with templates** (`internal.tpl()`, see CONTRIBUTING.md): `{{name}}` escapes the value, and `{{{name}}}` is only for markup another template made.
- **Follow the code style** in CONTRIBUTING.md: four-space indents, and a call split over several lines names its arguments.
- **Markdown:** one line per paragraph or list item; no line breaks inside paragraphs.
- **The repository is public:** never commit `.env`, secrets, personal details or links to private documents.

## Checking your work

1. `scripts/apply` (or `scripts/reset --yes` for a fresh database with sample data). Fix every `warning:` it prints, including plpgsql_check's findings: CI fails on them.
2. The tests: `cd tests && npm test`, against the running stack with the sample data. They're Playwright integration tests, one file per feature; add or extend the one for the feature you change, not unit tests. `npx playwright test <name> --no-deps` runs one file without the crawl that goes first.
3. For the Dockerfiles, `scripts/db-start.sh`, `scripts/initdb.sh`, `scripts/migrate.sh` or the Compose files: run the images alone, as CI and Railway do: `COMPOSE_FILE=docker-compose.yml scripts/reset --yes`, then the tests.
4. For refactors that shouldn't change behaviour, diff `pg_dump --schema-only` before and after.

Details for each are in CONTRIBUTING.md under Testing. Pull requests run 1 and 2 in CI (`.github/workflows/checks.yml`) on the images alone, plus an upgrade from the base branch's database (deployed by restarting, as on Railway, then the crawl) and a check that no migration that has run was edited; run them locally first anyway.

## Environment notes

- Docker must be running. The stack uses host ports 80 and 443 (Caddy) and 8025 (Mailpit); the tests read email from Mailpit on 8025.
- `docker-compose.override.yml` bind-mounts `sql/`, the database scripts, `caddy/` and `static/` for development. `COMPOSE_FILE=docker-compose.yml` leaves it out, and must stay set for every `docker compose` and `scripts/` command on that stack.
- On Docker Desktop, bind mounts only work for shared paths (the home directory by default), so a throwaway compose file that mounts files belongs under the repository, not in `/tmp`.
- `npx playwright install chromium` puts the browser in `~/.cache/ms-playwright`.
- Docker Desktop's file sharing can keep showing the containers a file's old contents after an edit that replaces the file (`sed -i`, `perl -i`, some editors), so `scripts/apply` loads stale SQL. Rewrite the file in place (`cat f > tmp && cat tmp > f`) and apply again.
- The Railway CLI can see production. Name the project and environment rather than relying on the folder's link, which may be stale: `railway status --project SkywayHero --environment production`, `railway deployment list --project SkywayHero --environment production --service db`, `railway logs --project SkywayHero --environment production --service db --lines 100`. Only read with it: a push to `main` is the deploy.

## Current state

- **What works:** search and Discover, building and place pages, routes through skyways and tunnels, reviews, the lunch planner with live updates, accounts, suggested edits, the admin pages and email. The "What's where" table in CONTRIBUTING.md maps each to its code.
- **Deployed** on Railway at <https://skywayhero.com>: one environment, `production`, with the `db`, `postgrest` and `caddy` services (Deploy on Railway in CONTRIBUTING.md). A push to `main` deploys it, and CI runs only on pull requests, so a change pushed straight to `main` reaches production without CI.
- **Look:** Oat styles the pages in the Lunch Club look (thick ink outlines, hard shadows, pink and yellow on cream, set in Space Grotesk and Archivo Black from `static/fonts/`; Oat's variables are at the top of `static/site.css`). The map fills the window on home, search, building, place and route pages, with streets drawn under the skyways. A planned route is drawn in the darkest ink (yellow in the dark) and the rest of the map fades, so it doesn't rely on colour. The emails copy the look in inline styles (`sql/lib/mail.sql`).
- **Map and routes:** markers and names stay the same size on screen as the map zooms, and the browser shows only the names that fit (`static/app.js`). The skyway graph's nodes are buildings and junctions, where a building opens onto a tunnel partway along it or tunnels and skyways fork (`data.junctions`; see Design decisions in CONTRIBUTING.md). A closed skyway (`data.skyway_links.closed_until`) is dotted on the map, and routes skip it.
- **Accounts:** each person has a username, unique ignoring case and made of letters, digits, dots, dashes and underscores, and one or more email addresses (`data.user_emails`). They sign in with their username or any of their addresses, add and remove addresses on `/account`, and get mail at the primary one. Addresses aren't verified, at sign-up or when added.
- **Lunch invites:** by username or email address. The invite box suggests usernames as you type, the people you've had lunch with most recently first (counting upcoming plans, not cancelled ones), leaving out anyone already coming or invited (`api.lunch_invite_matches`; `static/app.js` fills the box and handles the arrow keys). A username's invite goes to their primary address, and the plan shows the username, not the address. Live updates hold off while someone types in the plan (`static/app.js`).
- **Suggested edits:** signed-in people report a problem from a place, a building, each skyway in Connects to, or a review (`/suggest`), and admins apply it, mark it done or reject it at `/admin/suggestions`.
- **Errors:** a failed page load gets a static page from `static/errors/` instead of PostgREST's JSON (Not found, Something went wrong, or Back in a moment for a 503 or when PostgREST can't be reached), and so does an unknown URL. A failed htmx request toasts "Something went wrong. Try again.", with the database's message only on `localhost`.
- **Telemetry:** admins see usage counts and per-endpoint requests and timing at `/admin/stats` (`sql/lib/telemetry.sql`); Caddy logs each request as JSON without IPs or headers, which Railway's log view shows as a "handled request" line with the method, URI, status and duration; Postgres logs statements over 500 ms without their parameters. pg_cron doesn't log its runs (`cron.log_statement` is off in `db/Dockerfile`): they're in `cron.job_run_details`, kept for a week, and a failing job's error is still logged.
- **Data:** development and CI run on sample data (`sql/seed/sample.sql`): real downtown buildings on an approximate street grid, a sketch of the skyway links plus the tunnel by City Hall, and fictional businesses and people. OpenStreetMap data for the real network is kept out of git, in `data/`: `mpls_data.sql` (124 buildings, 4 junctions, the skyway links and 53 street rows) loads by hand into a database started with `SEED=false`, and `mpls_businesses.sql` has 204 businesses still to be checked by hand. Production runs on those 124 buildings, with its own places rather than the sample ones. With that data the map renders in about 5 ms (`internal.map_svg` runs with JIT off), and placing the names after a zoom takes at most about 10 ms. A map drawn from it must credit "© OpenStreetMap contributors", which the app doesn't do yet, so production's map is missing the credit, and its footer and Help still say the data are samples.
- **Health:** `/health` answers 200 once the database has migrated since it started, and 503 before that or after a failed migrate. The database's Compose healthcheck runs it, so `docker compose up --wait` waits for the deploy's SQL. Production doesn't use it yet: Caddy's Healthcheck Path on Railway and an uptime monitor still need setting up (Deploy on Railway in CONTRIBUTING.md).
- **Tests:** Playwright in `tests/`, one file per feature (search, places, routes, accounts, reviews, lunch, suggestions, admin, errors), after a crawl of every page reachable from home (`pages.spec.js`). They cover the lunch flow in two or three browsers with live updates, the emails in Mailpit, suggested edits applied by an admin, and the error pages. `scripts/smoke` and the Railway simulation were removed in their favour.
- **Tested locally:** every page, search and Discover, routes, the lunch flow with live updates in two browsers (including editing a plan's details, or typing in the invite box, while someone votes), invites by username from the suggestions and by email, suggested edits, the error pages, usernames and emails, email through Mailpit, and Railway's setup run locally (including a database restart, which shows Back in a moment, then the page). Pages were checked in screenshots, desktop and phone.
- **Not tested yet:** sending email through Resend, Railway's older IPv6-only private networks (local Docker networks are IPv4), and panning and zooming the map on real phones (only Chromium with touch emulation).
- **Open question** in issue #7 (recurring lunches): pick the top-voted place automatically when nobody picks one?
