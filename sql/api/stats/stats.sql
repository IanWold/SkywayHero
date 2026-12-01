-- GET /admin/stats  For admins: how much the app is used, and how busy and fast each endpoint is.

create or replace function api.stats() returns api."text/html"
language plpgsql stable as $$
declare
  usage_rows text;
  endpoint_rows text;
begin
  if not internal.is_admin() then
    return internal.admins_only('see the stats');
  end if;

  select string_agg(format('<tr><th>%s</th><td class="align-right">%s</td><td class="align-right">%s</td><td class="align-right">%s</td></tr>',
                           u.what, internal.fmt_count(u.last_7_days), internal.fmt_count(u.last_30_days),
                           internal.fmt_count(u.all_time)), '' order by u.position)
    into usage_rows
    from internal.usage_stats() with ordinality u(what, last_7_days, last_30_days, all_time, position);

  select string_agg(format('<tr><td><code>%s</code></td><td class="align-right">%s</td><td class="align-right">%s ms</td><td class="align-right">%s ms</td></tr>',
                           internal.h(e.endpoint), internal.fmt_count(e.requests), internal.fmt_count(e.average_ms),
                           internal.fmt_count(e.slowest_ms)), '' order by e.position)
    into endpoint_rows
    from internal.endpoint_stats_last_week() with ordinality e(endpoint, requests, average_ms, slowest_ms, position);

  return internal.page('Stats', format($html$
<div class="row"><div class="col-8 offset-2">
<h1>Stats</h1>
<h2>People and lunches</h2>
<table>
  <thead><tr><th></th><th class="align-right">Last 7 days</th><th class="align-right">Last 30 days</th><th class="align-right">All time</th></tr></thead>
  <tbody>%s</tbody>
</table>
<h2>Endpoints, last 7 days</h2>
%s
</div></div>$html$,
    usage_rows,
    coalesce('<table><thead><tr><th>Endpoint</th><th class="align-right">Requests</th><th class="align-right">Average</th>'
             '<th class="align-right">Slowest</th></tr></thead><tbody>' || endpoint_rows || '</tbody></table>'
             '<p class="text-light mt-2"><small>Requests that completed, saved from the database''s counters every hour.</small></p>',
             '<p class="text-light">Nothing yet: the counts are saved every hour.</p>')));
end $$;
