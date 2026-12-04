-- Scheduled jobs (pg_cron; times are UTC). Re-runnable: cron.schedule replaces a
-- job with the same name. Jobs run only on the primary.

select cron.schedule('send-email', '10 seconds', 'select internal.send_pending()');

-- Read model for listings and search ranking.
select cron.schedule('refresh-ratings', '* * * * *', 'refresh materialized view concurrently data.business_ratings');

-- Soft-deleted reviews are purged after 30 days.
select cron.schedule('purge-reviews', '0 9 * * *', $$delete from data.reviews where deleted_at < now() - interval '30 days'$$);

select cron.schedule('purge-request-keys', '30 9 * * *', $$delete from data.request_keys where created_at < now() - interval '2 days'$$);

-- Endpoint counters for the stats page (sql/lib/telemetry.sql), kept for 90 days.
select cron.schedule('save-endpoint-stats', '0 * * * *', 'select internal.save_endpoint_stats()');

select cron.schedule('purge-endpoint-stats', '45 9 * * *', $$delete from data.endpoint_stats where taken_at < now() - interval '90 days'$$);

-- pg_cron records every run (about 10,000 a day, mostly send-email); a week is kept.
select cron.schedule('purge-cron-runs', '15 9 * * *', $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$);
