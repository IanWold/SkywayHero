-- 0009: sign in with username or email
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- api.login's first parameter takes a username or an email address, and is named
-- for it (create or replace can't rename a parameter).
drop function if exists api.login(text, text, text);
