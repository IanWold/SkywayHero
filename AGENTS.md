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
- **Escape all user text** with `internal.h()` before it goes into HTML.
- **Markdown:** one line per paragraph or list item; no line breaks inside paragraphs.
- **The repository is public:** never commit `.env`, secrets, personal details or links to private documents.

## Checking your work

1. `scripts/apply` (or `scripts/reset --yes` for a fresh database with sample data).
2. `scripts/smoke`.
3. `tests/browser` (`npm test`) for anything touching pages, htmx, `static/`, Caddy or live updates.
4. `tests/railway-sim/compose.yml` for the Dockerfiles, `scripts/db-start.sh`, `scripts/initdb.sh`, `scripts/migrate.sh` or the Caddy config.
5. The read replicas (`docker-compose.replicas.yml`) for routing or database startup changes.
6. For refactors that shouldn't change behaviour, diff `pg_dump --schema-only` before and after.

Details for each are in CONTRIBUTING.md under Testing.

## Environment notes

- Docker must be running. The stack uses host ports 80 and 443 (Caddy) and 8025 (Mailpit); the Railway simulation uses 8081.
- On Docker Desktop, bind mounts only work for shared paths (the home directory by default), so a throwaway compose file that mounts files belongs under the repository, not in `/tmp`.
- `npx playwright install chromium` puts the browser in `~/.cache/ms-playwright`.

## Current state (2026-11-27)

- Working and tested locally: every page, the lunch flow with live updates in two browsers, email through Mailpit, the read replicas, and the Railway simulation.
- Not tested yet: a real Railway deploy, sending email through Resend, and Railway's older IPv6-only private networks (local Docker networks are IPv4).
- The map data is a sketch and the businesses and people are fictional (`sql/seed/sample.sql`); replacing them is issue #1.
- Open question in issue #7 (recurring lunches): pick the top-voted place automatically when nobody picks one?
