-- Telemetry for the admins' stats page (/admin/stats): counts of what people do, from the
-- tables that already record it, and how often each endpoint runs and how long it takes,
-- from pg_stat_statements. The readers are security definer because they count everyone's
-- rows; they return nothing unless you're an admin.

-- Each hour (sql/jobs/schedule.sql): sum the statement counters by endpoint, the api function
-- each PostgREST query calls, save them, and start the counters again.
create or replace function internal.save_endpoint_stats() returns void
language plpgsql as $$
begin
    insert into data.endpoint_stats (endpoint, calls, total_ms, max_ms)
    select substring(s.query from '"api"\."(\w+)"'), sum(s.calls), sum(s.total_exec_time), max(s.max_exec_time)
    from public.pg_stat_statements s
    where s.query ~ '"api"\."\w+"'
    group by 1;
    perform public.pg_stat_statements_reset();
end $$;

create or replace function internal.usage_stats()
returns table (what text, last_7_days bigint, last_30_days bigint, all_time bigint)
language sql stable security definer set search_path = '' as $$
    with since as (
        select now() - interval '7 days' as week, now() - interval '30 days' as month
    ),

    counts as (
        select
            1 as ord,
            'New accounts' as what,
            count(*) filter (where u.created_at > week) as last_7_days,
            count(*) filter (where u.created_at > month) as last_30_days,
            count(*) as all_time
        from data.users u, since
        union all
        select
            2,
            'People planning lunch',
            count(distinct e.actor) filter (where e.at > week),
            count(distinct e.actor) filter (where e.at > month),
            count(distinct e.actor)
        from data.events e, since
        union all
        select
            3,
            'Lunch plans',
            count(*) filter (where e.at > week),
            count(*) filter (where e.at > month),
            count(*)
        from data.events e, since
        where e.type = 'PlanCreated'
        union all
        select
            4,
            'Lunches decided',
            count(*) filter (where e.at > week),
            count(*) filter (where e.at > month),
            count(*)
        from data.events e, since
        where e.type = 'PlanDecided'
        union all
        select
            5,
            'Votes',
            count(*) filter (where e.at > week),
            count(*) filter (where e.at > month),
            count(*)
        from data.events e, since
        where e.type = 'VoteCast'
        union all
        select
            6,
            'Reviews',
            count(*) filter (where r.created_at > week),
            count(*) filter (where r.created_at > month),
            count(*)
        from data.reviews r, since
    )

    select what, last_7_days, last_30_days, all_time
    from counts
    where internal.is_admin()
    order by ord
$$;

-- Busiest first. Only requests that completed are counted.
create or replace function internal.endpoint_stats_last_week()
returns table (endpoint text, requests bigint, average_ms bigint, slowest_ms bigint)
language sql stable security definer set search_path = '' as $$
    select s.endpoint, sum(s.calls)::bigint, round(sum(s.total_ms) / sum(s.calls))::bigint, round(max(s.max_ms))::bigint
    from data.endpoint_stats s
    where s.taken_at > now() - interval '7 days' and internal.is_admin()
    group by s.endpoint
    order by 2 desc, 1
$$;
