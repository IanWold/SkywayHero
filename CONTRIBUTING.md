# Contributing to SkywayHero

How the code is organized and how to work on it. To get the app running first, see [Run it](README.md#run-it) in the README; for how changes reach production, see [Deploy on Railway](README.md#deploy-on-railway).

## What's where

| Feature | Pattern | Code |
|---|---|---|
| Pages and fragments, friendly URLs | `api` functions returning `api."text/html"` | `sql/api/`, `caddy/Caddyfile` |
| Accounts | bcrypt + JWT in an HttpOnly cookie, signed in SQL | `sql/api/auth/`, `sql/lib/auth.sql` |
| Permissions | Roles, column grants, row-level security | `sql/security/` |
| Place search | Generated `tsvector` + GIN, prefix matching, updates as you type | `sql/components/places.sql` |
| Walking routes | Dijkstra over skyway links, respects building hours and stairs | `sql/lib/skyway.sql` |
| Skyway map | SVG drawn by SQL from building coordinates | `sql/components/map.sql` |
| Reviews | Row-level security; soft delete; ratings read model refreshed by pg_cron | `sql/api/review/`, `sql/components/reviews.sql` |
| Group lunch | Event sourcing (`data.events` → projections) | `sql/lib/events.sql`, `sql/api/lunch/` |
| Fair suggestions | Walk time from every participant; rank by votes, then by the longest walk | `sql/lib/lunch.sql` |
| Live updates | Trigger → pg_net → Mercure → SSE → htmx refetch | `sql/lib/realtime.sql`, `sql/api/lunch/lunch.sql` |
| Email (welcome, invites, decisions) | Transactional outbox drained by pg_cron every 10 s | `sql/lib/mail.sql`, `sql/jobs/schedule.sql` |
| Double-submit safety | Idempotency key in the form | `sql/api/lunch/create.sql` |
| Concurrent edits | `version` column, conflict message | `sql/api/lunch/update.sql`, `sql/api/business/save.sql` |
| Change history | Generic audit trigger | `sql/lib/audit.sql` |
| Admin | Add, edit and close places (`/admin/places/new`) | `sql/api/business/` |
| Read replicas | Commands → primary, queries → replicas, routed by Caddy | `docker-compose.replicas.yml`, `caddy/routing/` |

## Layout

```
.
├── docker-compose.yml            db, postgrest, caddy (Mercure), mailpit
├── docker-compose.replicas.yml   optional: two read replicas + their PostgRESTs
├── db/Dockerfile                 postgres:17 + pg_net + pg_cron + sql/ (built from the repo root)
├── caddy/
│   ├── Dockerfile                Caddy with Mercure + Caddyfile + static/
│   ├── Caddyfile                 site, friendly URLs, Mercure hub, 401 → /login
│   └── routing/                  primary.caddy | replicas.caddy (POSTGREST_ROUTING)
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
│   ├── psql, smoke, reset        a psql shell; check every page; start over
│   ├── migrate.sh                in the db container: pending migrations + code.sql, one transaction
│   ├── initdb.sh                 in the db container: first start (migrate, secrets, sample data)
│   └── db-start.sh               in the db container: starts Postgres, then migrates
└── static/                       htmx, SSE extension, app.js (toasts), site.css
```

Everything in `lib/` and `components/` lives in the `internal` schema, which isn't exposed over HTTP. Only `api/` functions are endpoints.

## Everyday work

The database has two kinds of SQL. **Migrations** (`sql/migrations/`) change tables and run once each, in order; `private.schema_migrations` records which have run, with a checksum. **Code** (everything `sql/code.sql` includes: views, functions, triggers, policies, grants, jobs) is re-created on every run. `scripts/migrate.sh` applies pending migrations and then all of the code in one transaction, so a deploy either lands completely or rolls back. It runs every time the database starts and from `scripts/apply`.

- **Change an endpoint or helper:** edit the file, then `scripts/apply sql/api/place/place.sql` to reload just that file (plus the grants, and PostgREST's schema cache). `scripts/apply` with no arguments runs the full migrate.
- **Add an endpoint:** for `/rpc/<resource>_<action>`, create `sql/api/<resource>/<action>.sql` with `create or replace function api.<resource>_<action>(...) returns api."text/html"` (a page named after its resource, like `api.lunch`, is `sql/api/lunch/lunch.sql`). Add an `\ir` line for it to `sql/code.sql` and apply it. `scripts/apply` warns about any file `code.sql` doesn't include. Anonymous users can call it unless you add its name to the members-only list in `sql/security/grants.sql`. For a friendly URL, add a `rewrite` in `caddy/Caddyfile`.
- **Change tables:** `scripts/new-migration add cuisine to businesses` creates `sql/migrations/0002_add_cuisine_to_businesses.sql`. Write the `alter table` (and any data fix) there, then run `scripts/apply`. Never edit a migration that has run anywhere: migrate refuses, and a fix goes in a new migration. Views and row-level security policies are dropped before migrations run and re-created after, so a migration can change any column they use. Migrations run inside a transaction, so `create index concurrently` isn't available. Keep `sql/` in git: with the data, logic and templates all in Postgres, `pg_dump` is a full backup and `sql/` is the source.
- **psql:** `scripts/psql`, or `scripts/psql -c "select * from data.outbox order by id desc limit 5"`
- **Make someone an admin:** `scripts/psql -c "update data.users set is_admin = true where email = 'you@example.com'"`
- **Start over with fresh sample data:** `scripts/reset --yes` (set `SEED=false` in `.env` for an empty database)
- **Rebuild lunch projections from events:** `scripts/psql -c "select internal.rebuild_lunch_projections()"`

Helpers worth knowing when writing pages: `internal.h()` escapes everything user-supplied (format and `||` don't). `internal.page()` / `internal.respond()` wrap a fragment in the layout. `internal.flash()` shows a toast, and `internal.reject()` shows an error toast without swapping anything. `internal.redirect()` sends `HX-Redirect`.

## Read replicas (CQRS)

```sh
docker compose -f docker-compose.yml -f docker-compose.replicas.yml up -d
```

This adds two streaming replicas, each with its own PostgREST, and switches Caddy to `routing/replicas.caddy`. `GET` goes to a replica; `POST`, the next 5 seconds of the writer's requests (`wrote=1` cookie), and SSE refetches (`X-Fresh: 1`) go to the primary. `api.lunch_decide` waits for both replicas (`remote_apply`), and those commits hang while a replica is down. Replica PostgRESTs can't hear `notify pgrst`; `scripts/apply` restarts them. To go back to one database, run `scripts/reset --yes`, or drop the slots (`select pg_drop_replication_slot('replica_1')`, and the same for `replica_2`) so the primary doesn't keep WAL for replicas that are gone.

## Deploy on Railway

Railway runs each container as its own service. It doesn't run `docker-compose.yml`, and it terminates HTTPS at its edge. The images carry everything they need (`db/Dockerfile` copies in `sql/`; `caddy/Dockerfile` copies in the Caddyfile and `static/`). The database migrates every time it starts, so pushing to GitHub redeploys the database and new migrations and code go live. Mailpit is replaced by Resend. The read-replica setup ([CONTRIBUTING.md](CONTRIBUTING.md#read-replicas-cqrs)) is not covered.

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
   Under Settings → Networking, generate a domain for port 8080, or add your own domain. `SITE_ADDRESS=:8080` means plain HTTP; Railway's edge does HTTPS.
6. **Watch paths**, so a push redeploys only what changed: `db` gets `/db/**`, `/sql/**`, `/scripts/initdb.sh`, `/scripts/migrate.sh` and `/scripts/db-start.sh`. `caddy` gets `/caddy/**` and `/static/**`.
7. **Deploy** `db` first, then `postgrest` and `caddy`. With `SEED=true`, check the site with `BASE=https://<your domain> scripts/smoke`.

After launch:

- **SQL changes** (migrations and code): push. The database restarts and migrates, and PostgREST picks up the new functions. If a migration fails, the database keeps the previous schema and code and logs `migrate FAILED`; Railway can't detect that, so check the `db` logs after a deploy with a migration.
- **Secrets:** changing a variable doesn't update the copy in `private.secrets`; update the row too (`railway ssh --service db`, then `psql -U postgres`).
- **Live updates:** Railway closes SSE connections after 15 minutes. Mercure sends a heartbeat every 40 seconds, which avoids the 5-minute idle cutoff. The browser reconnects by itself.
- **Private networking:** Postgres, PostgREST (`*6`) and Caddy all listen on IPv6 as well as IPv4. That covers Railway environments created before October 2025, which are IPv6-only.
- **Email:** without a working Resend key, the outbox retries each message 5 times and gives up. The rest of the app is unaffected.
- **Errors:** PostgREST's JSON error messages reach the browser as toasts. That's useful in development; on a public site, catch errors in functions and return friendly HTML instead.
- **Elsewhere** (a VPS with Docker): set `SITE_ADDRESS` and `APP_ORIGIN` in `.env` to your domain and run the compose file. Caddy gets certificates itself.

## Sample data

`sql/seed/sample.sql` is development data. The buildings are real downtown buildings, but **their coordinates come from an approximate street grid and the skyway links are a sketch** (all marked unverified). Skyway hours are invented. **The businesses and people are fictional.** Replace them with surveyed data before trusting a route.
