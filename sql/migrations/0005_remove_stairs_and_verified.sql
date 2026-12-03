-- 0005: remove stairs and verified skyways
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).


-- Every skyway is step-free (checked against the ADA), and links aren't marked
-- as walked or not, so routes no longer track either.
alter table data.skyway_links
  drop column step_free,
  drop column verified;

-- Functions that lost a parameter (create or replace would keep the old ones
-- alongside, and calls with fewer arguments would be ambiguous).
drop function if exists internal.walk_times(bigint, timestamptz, boolean);
drop function if exists internal.walk_path(bigint, bigint, timestamptz, boolean);
drop function if exists internal.route_steps(bigint, bigint, timestamptz, boolean);
drop function if exists internal.skyway_link_row(text, text, text, int, boolean, boolean);
drop function if exists api.route(text, text, text, text);
