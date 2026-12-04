-- Row-level security. Permissions live on the tables, so they hold for every
-- endpoint, including ones written later. Re-runnable: each policy is dropped and
-- created again.
--
--   businesses    everyone reads; admins insert and update
--   skyway_links  everyone reads; admins close and reopen them
--   users         everyone reads names; you update your own row
--   user_emails   you read, add, change and remove your own
--   reviews       everyone reads; you insert and update your own; admins remove any
--   suggestions   you send your own; admins read and resolve them
--   lunch_*       participants only; no write grants (changes are events, sql/lib/events.sql)

alter table data.businesses enable row level security;

drop policy if exists businesses_read on data.businesses;
create policy businesses_read on data.businesses for select using (true);

drop policy if exists businesses_admin_insert on data.businesses;
create policy businesses_admin_insert on data.businesses for insert to web_user
    with check (internal.is_admin());

drop policy if exists businesses_admin_update on data.businesses;
create policy businesses_admin_update on data.businesses for update to web_user
    using (internal.is_admin()) with check (internal.is_admin());

alter table data.skyway_links enable row level security;

drop policy if exists skyway_links_read on data.skyway_links;
create policy skyway_links_read on data.skyway_links for select using (true);

drop policy if exists skyway_links_admin_update on data.skyway_links;
create policy skyway_links_admin_update on data.skyway_links for update to web_user
    using (internal.is_admin()) with check (internal.is_admin());

alter table data.users enable row level security;

drop policy if exists users_read on data.users;
create policy users_read on data.users for select using (true);

drop policy if exists users_update_self on data.users;
create policy users_update_self on data.users for update to web_user
    using (id = internal.uid()) with check (id = internal.uid());

alter table data.user_emails enable row level security;

drop policy if exists user_emails_own on data.user_emails;
create policy user_emails_own on data.user_emails for all to web_user
    using (user_id = internal.uid()) with check (user_id = internal.uid());

alter table data.reviews enable row level security;

drop policy if exists reviews_read on data.reviews;
create policy reviews_read on data.reviews for select using (true);

drop policy if exists reviews_insert_own on data.reviews;
create policy reviews_insert_own on data.reviews for insert to web_user
    with check (user_id = internal.uid());

drop policy if exists reviews_update_own on data.reviews;
create policy reviews_update_own on data.reviews for update to web_user
    using (user_id = internal.uid() and deleted_at is null)
    with check (user_id = internal.uid());

drop policy if exists reviews_admin_update on data.reviews;
create policy reviews_admin_update on data.reviews for update to web_user
    using (internal.is_admin()) with check (internal.is_admin());

alter table data.suggestions enable row level security;

drop policy if exists suggestions_insert_own on data.suggestions;
create policy suggestions_insert_own on data.suggestions for insert to web_user
    with check (user_id = internal.uid());

drop policy if exists suggestions_admin_read on data.suggestions;
create policy suggestions_admin_read on data.suggestions for select to web_user
    using (internal.is_admin());

drop policy if exists suggestions_admin_update on data.suggestions;
create policy suggestions_admin_update on data.suggestions for update to web_user
    using (internal.is_admin()) with check (internal.is_admin());

alter table data.lunch_plans enable row level security;

alter table data.lunch_participants enable row level security;

alter table data.lunch_votes enable row level security;

alter table data.lunch_invites enable row level security;

alter table data.events enable row level security;

drop policy if exists lunch_plans_read on data.lunch_plans;
create policy lunch_plans_read on data.lunch_plans for select to web_user
    using (internal.in_plan(id));

drop policy if exists lunch_participants_read on data.lunch_participants;
create policy lunch_participants_read on data.lunch_participants for select to web_user
    using (internal.in_plan(plan_id));

drop policy if exists lunch_votes_read on data.lunch_votes;
create policy lunch_votes_read on data.lunch_votes for select to web_user
    using (internal.in_plan(plan_id));

drop policy if exists lunch_invites_read on data.lunch_invites;
create policy lunch_invites_read on data.lunch_invites for select to web_user
    using (internal.in_plan(plan_id));

drop policy if exists events_read on data.events;
create policy events_read on data.events for select to web_user
    using (case when stream like 'lunch:%' then internal.in_plan(split_part(stream, ':', 2)::bigint) else false end);
