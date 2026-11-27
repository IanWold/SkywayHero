-- Scheduled jobs (pg_cron; times are UTC). Re-runnable: cron.schedule replaces a
-- job with the same name. Jobs run only on the primary.

select cron.schedule('send-email', '10 seconds', 'select internal.send_pending()');

-- Read model for listings and search ranking.
select cron.schedule('refresh-ratings', '* * * * *',
  'refresh materialized view concurrently data.business_ratings');

-- Soft-deleted reviews are purged after 30 days.
select cron.schedule('purge-reviews', '0 9 * * *',
  $$delete from data.reviews where deleted_at < now() - interval '30 days'$$);

select cron.schedule('purge-request-keys', '30 9 * * *',
  $$delete from data.request_keys where created_at < now() - interval '2 days'$$);
