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

1. `scripts/apply` (or `scripts/reset --yes` for a fresh database with sample data).
2. `scripts/smoke`.
3. `tests/browser` (`npm test`) for anything touching pages, htmx, `static/`, Caddy or live updates.
4. `tests/railway-sim/compose.yml` for the Dockerfiles, `scripts/db-start.sh`, `scripts/initdb.sh`, `scripts/migrate.sh` or the Caddy config.
5. The read replicas (`docker-compose.replicas.yml`) for routing or database startup changes.
6. For refactors that shouldn't change behaviour, diff `pg_dump --schema-only` before and after.

Details for each are in CONTRIBUTING.md under Testing. Pull requests run 1 to 4 in CI (`.github/workflows/checks.yml`), plus an upgrade from the base branch's database and a check that no migration that has run was edited; run them locally first anyway.

## Environment notes

- Docker must be running. The stack uses host ports 80 and 443 (Caddy) and 8025 (Mailpit); the Railway simulation uses 8081.
- On Docker Desktop, bind mounts only work for shared paths (the home directory by default), so a throwaway compose file that mounts files belongs under the repository, not in `/tmp`.
- `npx playwright install chromium` puts the browser in `~/.cache/ms-playwright`.
- Docker Desktop's file sharing can keep showing the containers a file's old contents after an edit that replaces the file (`sed -i`, `perl -i`, some editors), so `scripts/apply` loads stale SQL. Rewrite the file in place (`cat f > tmp && cat tmp > f`) and apply again.

## Current state (2026-11-29)

- The redesign is in: Oat styles the pages in the Lunch Club look (thick ink outlines, hard shadows, pink and yellow on cream, set in Space Grotesk and Archivo Black from `static/fonts/`; Oat's variables are at the top of `static/site.css`), and the map fills the window on home, search, building, place and route pages, with streets drawn under the skyways. A planned route is drawn in the darkest ink (yellow in the dark) and the rest of the map fades, so it doesn't rely on colour. The emails copy the look in inline styles (`sql/lib/mail.sql`).
- Working and tested locally: every page, search and Discover, routes, the lunch flow with live updates in two browsers (including editing a plan's details while someone votes), email through Mailpit, and the Railway simulation. The read replicas were tested before the redesign.
- Not tested yet: a real Railway deploy, sending email through Resend, Railway's older IPv6-only private networks (local Docker networks are IPv4), panning and zooming the map on real phones (only Chromium with touch emulation), and how Railway's log view shows Caddy's JSON access log.
- The map data is a sketch and the businesses and people are fictional (`sql/seed/sample.sql`); replacing them is issue #1. The map keeps its markers and names the same size on screen as it zooms, and the browser shows only the names that fit (`static/app.js`). With the OpenStreetMap data for issue #1 (`mpls_data.sql`: 124 buildings, 4 junctions, 53 street rows), the map renders in about 5 ms (`internal.map_svg` runs with JIT off); placing the names after a zoom took about 10 ms with the earlier, fuller 353 street rows.
- Junctions (2026-12-03): the skyway graph's nodes are buildings and junctions, where a building opens onto a tunnel partway along it or tunnels and skyways fork (`data.junctions`; see Design decisions in CONTRIBUTING.md). The sample data has the tunnel by City Hall. In the OpenStreetMap data, four junctions replace the links that stood in for them: two in the tunnel from the Federal Courthouse to the Haaf garage, one where the Gateway garage's bridge forks, and one where Ramp B's bridges fork.
- Suggested edits (2026-12-03, issue #2): signed-in people report a problem from a place, a building, each skyway in Connects to, or a review (`/suggest`), and admins apply, mark done or reject it at `/admin/suggestions`. A closed skyway (`data.skyway_links.closed_until`) is dotted on the map and routes skip it. Tested locally with the smoke checks, the browser tests and screenshots, desktop and phone.
- Error pages (2026-12-03, issue #10): a failed page load gets a static page from `static/errors/` instead of PostgREST's JSON (Not found, Something went wrong, Back in a moment for a 503 or when PostgREST can't be reached), and so does an unknown URL; a failed htmx request toasts "Something went wrong. Try again.", with the database's message only on `localhost`. Tested locally with the smoke checks, the browser tests, the Railway simulation (a database restart shows Back in a moment, then the page) and by stopping the database and PostgREST.
- Telemetry: admins see usage counts and per-endpoint requests and timing at `/admin/stats` (`sql/lib/telemetry.sql`); Caddy logs each request as JSON without IPs or headers; Postgres logs statements over 500 ms without their parameters.
- Open question in issue #7 (recurring lunches): pick the top-voted place automatically when nobody picks one?
