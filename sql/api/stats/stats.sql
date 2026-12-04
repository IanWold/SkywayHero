-- GET /admin/stats  For admins: how much the app is used, and how busy and fast each endpoint is.

create or replace function api.stats() returns api."text/html"
language plpgsql stable as $$
declare
    usage_rows    text;
    endpoint_rows text;
begin
    if not internal.is_admin() then
        return internal.admins_only('see the stats');
    end if;

    select string_agg(
        internal.tpl(
            template => '<tr><th>{{what}}</th><td class="align-right">{{week}}</td><td class="align-right">{{month}}</td><td class="align-right">{{all}}</td></tr>',
            vals => jsonb_build_object(
                'what', u.what,
                'week', internal.fmt_count(u.last_7_days),
                'month', internal.fmt_count(u.last_30_days),
                'all', internal.fmt_count(u.all_time)
            )
        ),
        ''
        order by u.position
    )
    into usage_rows
    from internal.usage_stats() with ordinality u(what, last_7_days, last_30_days, all_time, position);

    select string_agg(
        internal.tpl(
            template => '<tr><td><code>{{endpoint}}</code></td><td class="align-right">{{requests}}</td><td class="align-right">{{average}} ms</td><td class="align-right">{{slowest}} ms</td></tr>',
            vals => jsonb_build_object(
                'endpoint', e.endpoint,
                'requests', internal.fmt_count(e.requests),
                'average', internal.fmt_count(e.average_ms),
                'slowest', internal.fmt_count(e.slowest_ms)
            )
        ),
        ''
        order by e.position
    )
    into endpoint_rows
    from internal.endpoint_stats_last_week() with ordinality e(endpoint, requests, average_ms, slowest_ms, position);

    return internal.page(
        title => 'Stats',
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-8 offset-2">
    <h1>Stats</h1>
    <h2>People and lunches</h2>
    <table>
        <thead><tr><th></th><th class="align-right">Last 7 days</th><th class="align-right">Last 30 days</th><th class="align-right">All time</th></tr></thead>
        <tbody>{{{usage}}}</tbody>
    </table>
    <h2>Endpoints, last 7 days</h2>
    {{{endpoints}}}
</div></div>$html$,

            vals => jsonb_build_object(
                'usage', usage_rows,
                'endpoints', coalesce(
                    '<table><thead><tr><th>Endpoint</th><th class="align-right">Requests</th><th class="align-right">Average</th>'
                    '<th class="align-right">Slowest</th></tr></thead><tbody>' || endpoint_rows || '</tbody></table>'
                    '<p class="text-light mt-2"><small>Requests that completed, saved from the database''s counters every hour.</small></p>',
                    '<p class="text-light">Nothing yet: the counts are saved every hour.</p>'
                )
            )
        )
    );
end $$;
