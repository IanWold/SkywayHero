-- 0013: lunch preferences
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- Prices run from $ to $$$.
update data.businesses set price = 3 where price = 4;
alter table data.businesses drop constraint businesses_price_check;
alter table data.businesses add constraint businesses_price_check check (price between 1 and 3);

-- Dietary options a place lists, and the dietary needs someone sets on their account,
-- from one short list (internal.diets()). Someone's needs are private: grants.sql
-- doesn't let the web roles read them.
alter table data.businesses add column diets text[] not null default '{}'
    check (diets <@ array['vegetarian', 'vegan', 'gluten_free', 'halal', 'kosher']);
alter table data.users add column diets text[] not null default '{}'
    check (diets <@ array['vegetarian', 'vegan', 'gluten_free', 'halal', 'kosher']);

-- How a plan picks its place: the organizer picks it when starting the plan, everyone
-- votes and the most votes wins, or SkywayHero picks the place that suits the group
-- best. Plans so far took votes.
alter table data.lunch_plans add column choose_by text not null default 'votes'
    check (choose_by in ('organizer', 'votes', 'skywayhero'));

-- What each person is in the mood for in a plan (one of the food categories) and the
-- most they want to spend. Null is any.
alter table data.lunch_participants add column cuisine_id bigint references data.categories;
alter table data.lunch_participants add column budget smallint check (budget between 1 and 3);

-- Functions whose parameters or results change. scripts/migrate.sh re-creates functions
-- but never drops them, and one re-created with different parameters is a second
-- function beside the old one.
drop function if exists api.account_save(text, text);
drop function if exists api.business_save(text, text, text, text, bigint, bigint, text, text, text, text, text, text, text, text);
drop function if exists api.lunch_create(text, date, time, int, uuid);
drop function if exists internal.plan_teaser(text);
drop function if exists internal.lunch_suggestions(bigint);
drop function if exists internal.participant_row(text, text, boolean, boolean, bigint, text);
drop function if exists internal.suggestion_row(text, bigint, text, text, text, smallint, text, int, numeric, text[], boolean, boolean);
drop function if exists internal.where_to_card(int, text, int);
drop function if exists internal.decision_card(text, boolean, text, text, text, text, text, text);
