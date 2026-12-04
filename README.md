<div align="center">

# SkywayHero

An in-development guide for the Minneapolis skyway.

</div>

---

SkywayHero aims to be a complete guide to the Minneapolis skyway: the buildings it connects, the restaurants and shops you can reach without going outside, walking routes between them, group lunch planning, and more.

## Run it

Needs Docker with Compose.

```sh
scripts/setup                # writes .env with random secrets
docker compose up -d --build
scripts/smoke                # optional: checks every page and sign-in
```

- App: <https://localhost>. Caddy serves `localhost` with its own local certificate authority, so the browser warns once. Accept the warning, or trust the root certificate: `docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt .` and import it into your browser or OS.
- Email (development): <http://localhost:8025> (Mailpit catches everything the app sends)
- Demo accounts, password `skyway-demo`: `Alice` (admin), `Bob`, `Carol` and `Dave`. Sign in with the username or the email address (`alice@example.com` and so on).
- Demo lunch plan (sign in as Alice, Bob or Carol): <https://localhost/lunch/teamlunch>

Ports 80 and 443 must be free; change `HTTP_PORT`/`HTTPS_PORT` in `.env` if they aren't.

## Under the Hood

The tech stack follows the sage advice that _Postgres is all you need_:

| Piece | Job |
|---|---|
| PostgreSQL 17 | Tables, logic, HTML rendering, permissions (roles + row-level security) |
| pg_net, pg_cron | HTTP calls from SQL (live updates, email) and scheduled jobs; built into `db/Dockerfile` |
| PostgREST | `GET/POST /rpc/<name>` → `select api.<name>(...)`, returns the function's HTML |
| Caddy + Mercure | HTTPS, `/static`, friendly URLs → `/rpc/*`, session cookie → JWT header, error pages, SSE hub |
| htmx | One script tag; swaps fragments; the SSE extension refetches on "changed" events |
| Oat, Panzoom | Styling for plain HTML, and panning and zooming the map; small files in `static/` with the two fonts (Space Grotesk and Archivo Black), no build step |
| Mailpit/Resend | Mailpit is a development mail catcher; the outbox sends to Resend in production |

A request: the browser asks for `/places/second-floor-pho` → Caddy rewrites it to `/rpc/place?slug=second-floor-pho` and copies the `jwt` cookie into `Authorization` → PostgREST switches to `web_anon` or `web_user` and runs `api.place('second-floor-pho')` → the function returns HTML.

A lunch vote: `POST /rpc/lunch_vote` → the function appends a `VoteCast` event → a trigger projects it into `data.lunch_votes` → another trigger queues a Mercure publish with pg_net (sent only if the transaction commits) → the voter gets the refreshed fragment in the response; everyone else on the page gets an SSE `changed` event and refetches `/rpc/lunch_body`.
