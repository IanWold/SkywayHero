-- The request (who is asking, is it htmx) and the response (headers, status, toasts).

create or replace function internal.uid() returns bigint
language sql stable as $$
    select (nullif(current_setting('request.jwt.claims', true), '')::json ->> 'sub')::bigint
$$;

-- htmx sends HX-Request: true; PostgREST exposes request headers as JSON (names lowercased).
create or replace function internal.is_htmx() returns boolean
language sql stable as $$
    select coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'hx-request' = 'true', false)
$$;

-- Append a response header without overwriting earlier ones.
create or replace function internal.add_header(name text, value text) returns void
language sql as $$
    select set_config(
        'response.headers',
        (coalesce(nullif(current_setting('response.headers', true), ''), '[]')::jsonb
            || jsonb_build_array(jsonb_build_object(name, value)))::text,
        true
    );
$$;

create or replace function internal.redirect(url text) returns void
language sql as $$
    select internal.add_header('HX-Redirect', url);
$$;

create or replace function internal.set_status(code int) returns void
language sql as $$
    select set_config('response.status', code::text, true);
$$;

-- A toast in the browser (static/app.js listens for the "flash" event).
-- One HX-Trigger header per response; keep messages ASCII (header values).
create or replace function internal.flash(message text, kind text default 'info') returns void
language sql as $$
    select internal.add_header(
        name => 'HX-Trigger',
        value => json_build_object('flash', json_build_object('message', message, 'kind', kind))::text
    );
$$;

-- Tell htmx to leave the page as it is (an error toast, nothing to swap).
create or replace function internal.no_swap() returns void
language sql as $$
    select internal.add_header('HX-Reswap', 'none');
$$;

-- Toast an error and change nothing on the page.
create or replace function internal.reject(message text) returns text
language plpgsql as $$
begin
    perform internal.flash(message, 'error');
    perform internal.no_swap();
    return '';
end $$;
