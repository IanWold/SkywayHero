-- GET /rpc/place_results  Search results fragment; updates as you type.

-- The results fragment; also keeps the address bar shareable.
create or replace function api.place_results(q text default '', category text default '', sort text default '')
returns api."text/html"
language plpgsql stable as $$
begin
    perform internal.add_header(
        name => 'HX-Replace-Url',
        value =>
            '/places'
                || coalesce(
                    '?'
                        || nullif(
                            concat_ws(
                                '&',
                                case when q <> '' then 'q=' || internal.urlencode(q) end,
                                case when category <> '' then 'category=' || internal.urlencode(category) end,
                                case when sort <> '' then 'sort=' || internal.urlencode(sort) end
                            ),
                            ''
                        ),
                    ''
                )
    );
    return internal.place_results_html(q, category, sort);
end $$;
