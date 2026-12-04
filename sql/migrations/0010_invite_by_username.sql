-- 0010: invite by username
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- An invite goes to an email address, or to someone by their username: the mail goes to
-- their primary address, and the plan shows the username, not the address.
alter table data.lunch_invites drop constraint lunch_invites_pkey;
alter table data.lunch_invites alter column email drop not null;
alter table data.lunch_invites add column user_id bigint references data.users;
alter table data.lunch_invites add constraint lunch_invites_email_key unique (plan_id, email);
alter table data.lunch_invites add constraint lunch_invites_user_key unique (plan_id, user_id);
alter table data.lunch_invites add constraint lunch_invites_who_check check (num_nonnulls(email, user_id) = 1);

-- api.lunch_invite's second parameter takes a username or an email address, and is
-- named for it (create or replace can't rename a parameter).
drop function if exists api.lunch_invite(text, text);
