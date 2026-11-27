-- 0001: the initial schema. Applied once, in order, by scripts/migrate.sh, which
-- records it in private.schema_migrations. Never edit a migration after it has
-- been applied anywhere: write a new one (scripts/new-migration).
--
-- Migrations hold tables, indexes, sequences, roles, extensions and the
-- materialized view (it holds data). Functions, plain views, triggers, policies,
-- grants and jobs are in sql/code.sql and re-run on every migrate.

-- Extensions. pgcrypto ships with Postgres; pg_net and pg_cron are built into db/Dockerfile.

create extension if not exists pgcrypto;   -- crypt(), gen_salt(), hmac(), gen_random_bytes()

create extension if not exists pg_net;     -- async HTTP (Mercure publishes, email API)

create extension if not exists pg_cron;    -- scheduled jobs

-- pg_net grants everything in schema net to PUBLIC. Its queue holds Authorization
-- headers (Mercure token, email API key) while requests wait, so lock it down.
revoke all on schema net from public;

revoke all on all tables in schema net from public;

revoke all on all sequences in schema net from public;

revoke execute on all functions in schema net from public;

-- Schemas, and the media type that makes PostgREST send HTML.
--   data      tables, never exposed over HTTP
--   internal  helpers (sql/lib, sql/components), never exposed over HTTP
--   api       every function here is an endpoint: /rpc/<name> (sql/api)
--   private   secrets; no grants to the web roles at all

create schema data;      -- tables, never exposed over HTTP

create schema internal;  -- helpers, never exposed over HTTP

create schema api;       -- every function here is an HTTP endpoint (/rpc/<name>)

create schema if not exists private;  -- the migration runner creates it first, for its tracking table   -- secrets; no grants to the web roles at all

-- PostgREST sends a function's result as Content-Type: text/html when it returns this domain.
create domain api."text/html" as text;

-- Roles. PostgREST logs in as authenticator and switches to web_anon (no token)
-- or web_user (valid JWT). Passwords are set from .env by scripts/initdb.sh.

create role authenticator noinherit login;

create role web_anon nologin;

create role web_user nologin;

grant web_anon, web_user to authenticator;

-- Functions are executable by PUBLIC by default; every grant below is explicit.
alter default privileges revoke execute on functions from public;

revoke execute on all functions in schema public from public;

-- Secrets the web roles can never read (JWT key, Mercure key, email API key).
-- Filled from .env by scripts/initdb.sh. Only security definer functions call private.secret().

create table private.secrets (
  name  text primary key,
  value text not null
);

-- The skyway: buildings, their skyway hours, and the links between them.

create table data.buildings (
  id            bigint generated always as identity primary key,
  slug          text not null unique check (slug ~ '^[a-z0-9-]+$'),
  name          text not null,
  short_name    text,                                   -- map label
  address       text,
  lat           double precision not null,
  lon           double precision not null,
  skyway_level  smallint not null default 2,
  description   text,
  created_at    timestamptz not null default now()
);

-- Skyway hours. A building with no rows is treated as always open (hours unknown);
-- a building with rows is closed on any day that has no row.
create table data.building_hours (
  building_id  bigint not null references data.buildings on delete cascade,
  dow          smallint not null check (dow between 0 and 6),   -- 0 = Sunday, as extract(dow)
  opens        time not null,
  closes       time not null check (closes > opens),
  primary key (building_id, dow)
);

-- One row per skyway (or tunnel). Undirected: a_id < b_id.
create table data.skyway_links (
  id            bigint generated always as identity primary key,
  a_id          bigint not null references data.buildings on delete cascade,
  b_id          bigint not null references data.buildings on delete cascade,
  crossing      text,                                   -- 'over S 7th St'
  walk_seconds  int check (walk_seconds > 0),           -- filled from coordinates when null
  step_free     boolean not null default true,          -- false: stairs only
  verified      boolean not null default false,         -- surveyed, not just sketched
  check (a_id < b_id),
  unique (a_id, b_id)
);

-- Businesses reachable from the skyway, and their categories.

create table data.categories (
  id    bigint generated always as identity primary key,
  slug  text not null unique,
  name  text not null,
  kind  text not null check (kind in ('food', 'shop', 'service'))
);

create table data.businesses (
  id           bigint generated always as identity primary key,
  slug         text not null unique check (slug ~ '^[a-z0-9-]+$'),
  building_id  bigint not null references data.buildings,
  category_id  bigint not null references data.categories,
  name         text not null check (length(name) between 1 and 100),
  level        smallint not null default 2,             -- floor; 2 is skyway level downtown
  suite        text,
  description  text,
  tags         text,                                    -- extra search words: 'pho, banh mi, vegan'
  price        smallint check (price between 1 and 4),
  phone        text,
  website      text,
  hours_note   text,                                    -- 'Mon-Fri 7am-3pm'
  version      int not null default 1,                  -- optimistic concurrency for edits
  deleted_at   timestamptz,                             -- soft delete: closed businesses
  created_at   timestamptz not null default now(),
  search       tsvector generated always as (
                 setweight(to_tsvector('english', coalesce(name, '')), 'A') ||
                 setweight(to_tsvector('english', coalesce(tags, '')), 'B') ||
                 setweight(to_tsvector('english', coalesce(description, '')), 'C')) stored
);

create index businesses_search on data.businesses using gin (search);

create index businesses_building on data.businesses (building_id);

-- People with accounts.

create table data.users (
  id                bigint generated always as identity primary key,
  email             text not null unique check (email = lower(email) and email like '%_@_%'),
  display_name      text not null check (length(display_name) between 1 and 60),
  pw_hash           text not null,
  home_building_id  bigint references data.buildings,    -- where they usually start from
  is_admin          boolean not null default false,
  created_at        timestamptz not null default now()
);

-- Reviews, and the ratings read model (refreshed by sql/jobs/schedule.sql).

create table data.reviews (
  id           bigint generated always as identity primary key,
  business_id  bigint not null references data.businesses,
  user_id      bigint not null references data.users,
  rating       smallint not null check (rating between 1 and 5),
  body         text check (length(body) <= 2000),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz
);

create unique index reviews_one_per_user on data.reviews (business_id, user_id) where deleted_at is null;

-- Read model for listings and search ranking.
create materialized view data.business_ratings as
  select business_id, count(*)::int as reviews, round(avg(rating), 1) as avg_rating
    from data.reviews
   where deleted_at is null
   group by business_id;

create unique index business_ratings_pk on data.business_ratings (business_id);

-- Lunch plans, event sourced. data.events is the source of truth; the lunch_*
-- tables are projections kept current by a trigger (sql/lib/events.sql).

create table data.events (
  id       bigint generated always as identity primary key,
  stream   text not null,                -- 'lunch:42'
  type     text not null,                -- 'PlanCreated', 'VoteCast', ...
  payload  jsonb not null,
  actor    text,                         -- JWT sub
  at       timestamptz not null default now()
);

create index events_stream on data.events (stream, id);

create sequence data.lunch_plan_ids;

create table data.lunch_plans (
  id                   bigint primary key,
  code                 text not null unique,        -- share code used in links
  title                text not null,
  owner_id             bigint not null references data.users,
  lunch_at             timestamptz not null,
  max_walk_minutes     smallint not null default 10,
  status               text not null default 'open' check (status in ('open', 'decided', 'cancelled')),
  decided_business_id  bigint references data.businesses,
  version              int not null default 1,      -- optimistic concurrency for detail edits
  created_at           timestamptz not null
);

create table data.lunch_participants (
  plan_id            bigint not null references data.lunch_plans on delete cascade,
  user_id            bigint not null references data.users,
  start_building_id  bigint references data.buildings,
  joined_at          timestamptz not null,
  primary key (plan_id, user_id)
);

create table data.lunch_votes (
  plan_id      bigint not null references data.lunch_plans on delete cascade,
  user_id      bigint not null references data.users,
  business_id  bigint not null references data.businesses,
  at           timestamptz not null,
  primary key (plan_id, user_id, business_id)
);

create table data.lunch_invites (
  plan_id     bigint not null references data.lunch_plans on delete cascade,
  email       text not null,
  invited_by  bigint not null references data.users,
  at          timestamptz not null,
  primary key (plan_id, email)
);

-- Plumbing: idempotency keys, the email outbox, the audit log.

-- A hidden random key in a form makes a double submit a no-op.
create table data.request_keys (
  key         uuid primary key,
  user_id     bigint,
  result      text,                     -- where the first request redirected to
  created_at  timestamptz not null default now()
);

create table data.outbox (
  id          bigint generated always as identity primary key,
  to_email    text not null,
  subject     text not null,
  html        text not null,
  request_id  bigint,                   -- latest pg_net request
  attempts    int not null default 0,
  sent_at     timestamptz,
  created_at  timestamptz not null default now()
);

create table data.audit_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  table_name  text not null,
  op          text not null,            -- INSERT / UPDATE / DELETE
  row_id      bigint,
  actor       text,                     -- JWT sub; null for cron jobs and migrations
  old_row     jsonb,
  new_row     jsonb
);
