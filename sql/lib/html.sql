-- Escaping and URL helpers.

-- Escape user data before it goes into HTML. format('%s') and || do not escape.
-- Null stays null (format() prints it as ''), so optional bits can be written as
-- coalesce('<p>' || internal.h(x) || '</p>', '').
create or replace function internal.h(t text) returns text
language sql immutable as $$
  select replace(replace(replace(replace(replace(t,
    '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;')
$$;

create or replace function internal.urlencode(t text) returns text
language sql immutable as $$
  select coalesce(string_agg(
           case when b between 48 and 57 or b between 65 and 90 or b between 97 and 122
                     or b in (45, 46, 95, 126)
                then chr(b)
                else '%' || upper(lpad(to_hex(b), 2, '0')) end, '' order by i), '')
    from (select convert_to(coalesce(t, ''), 'UTF8') as bytes) s,
         generate_series(0, length(s.bytes) - 1) i,
         lateral (select get_byte(s.bytes, i) as b) x
$$;

-- Only same-site paths are allowed as a post-login redirect.
create or replace function internal.safe_next(next text) returns text
language sql immutable as $$
  select case when next = '/' or next ~ '^/[^/\\]' then next else '/' end
$$;

create or replace function internal.safe_url(u text) returns text
language sql immutable as $$
  select case when u ~* '^https?://[^\s"<>]+$' then u end
$$;
