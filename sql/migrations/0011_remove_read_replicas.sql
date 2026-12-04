-- 0011: remove read replicas
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).


-- The read replicas logged in as `replicator`, a role scripts/initdb.sh made in
-- every database, with REPLICATION_PASSWORD or, where that wasn't set (as on
-- Railway), a default password. It can stream a copy of the whole database, so it
-- goes with them. The line initdb.sh added to pg_hba.conf for it then matches no one.
drop role if exists replicator;
