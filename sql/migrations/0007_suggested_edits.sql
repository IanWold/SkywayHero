-- 0007: suggested edits
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- What people tell the admins is wrong with a place, a building, the skyway from one
-- building to another, or a review. Admins apply the change, reject it or mark it done
-- (sql/api/suggestion/).
create table data.suggestions (
  id              bigint generated always as identity primary key,
  user_id         bigint not null references data.users,
  business_id     bigint references data.businesses on delete cascade,
  building_id     bigint references data.buildings on delete cascade,
  to_building_id  bigint references data.buildings on delete cascade,  -- with building_id: the skyway between them
  review_id       bigint references data.reviews on delete cascade,
  problem         text not null check (problem in ('closed', 'reopened', 'hours', 'location', 'other', 'review')),
  closed_until    date,                                                 -- a closed skyway: the day it reopens, if known
  note            text check (length(note) <= 1000),
  status          text not null default 'open' check (status in ('open', 'applied', 'rejected', 'done')),
  created_at      timestamptz not null default now(),
  resolved_by     bigint references data.users,
  resolved_at     timestamptz,
  check (num_nonnulls(business_id, building_id, review_id) = 1),
  check (to_building_id is null or building_id is not null)
);

-- A skyway that's closed: the day it reopens ('infinity' until further notice). Routes
-- don't use it before then.
alter table data.skyway_links add column closed_until date;

-- Functions whose parameters or columns changed (create or replace would keep the
-- old ones alongside, or fail).
drop function if exists internal.neighbours(bigint);
drop function if exists internal.skyway_link_row(text, text, text, int);
drop function if exists internal.review_row(text, smallint, timestamptz, text);
