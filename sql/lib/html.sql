-- Escaping, URLs and small pieces of markup.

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

-- Small pieces of markup used across pages.

-- An icon (Lucide-style line drawing), hidden from screen readers: the button or
-- link around it carries the label. Close and edit are a size up.
create or replace function internal.icon(name text) returns text
language sql immutable as $$
  select format('<svg width="%1$s" height="%1$s" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" '
                'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">%2$s</svg>',
    case when name in ('close', 'edit') then 18 else 16 end,
    case name
      when 'search'      then '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>'
      when 'route'       then '<path d="M8 21v-8a3 3 0 0 1 3-3h9"/><path d="m16 6 4 4-4 4"/>'
      when 'close'       then '<path d="M18 6 6 18M6 6l12 12"/>'
      when 'edit'        then '<path d="M21.17 6.81a1 1 0 0 0-3.99-3.99L3.84 16.17a2 2 0 0 0-.5.83l-1.32 4.35a.5.5 0 0 0 .62.62l4.35-1.32a2 2 0 0 0 .83-.5z"/><path d="m15 5 4 4"/>'
      when 'zoom-in'     then '<path d="M12 5v14M5 12h14"/>'
      when 'zoom-out'    then '<path d="M5 12h14"/>'
      when 'restaurants' then '<path d="M6 3v5a2 2 0 0 0 4 0V3M8 10v11M17 21V3c-2 1.5-3 4-3 7v3h3"/>'
      when 'cafes'       then '<path d="M4 9h12v5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5z"/><path d="M16 11h1.5a2.5 2.5 0 0 1 0 5H16M8 3v3M12 3v3"/>'
      when 'landmarks'   then '<path d="m3 9 9-5 9 5z"/><path d="M6 12v6M10 12v6M14 12v6M18 12v6M3 21h18"/>'
      when 'shops'       then '<path d="M5 8h14l-1 13H6z"/><path d="M9 11V6a3 3 0 0 1 6 0v5"/>'
      when 'services'    then '<circle cx="6" cy="6" r="3"/><circle cx="6" cy="18" r="3"/><path d="M8.6 7.6 20 19M8.6 16.4 20 5"/>'
      when 'hotels'      then '<path d="M3 19V6M3 15h18v4M21 15v-3a3 3 0 0 0-3-3h-8v6"/><circle cx="7" cy="12" r="1.5"/>'
    end)
$$;

-- Names as a sentence: "Alice", "Alice and Bob", "Alice, Bob and Carol". Not escaped.
create or replace function internal.and_list(names text[]) returns text
language sql immutable as $$
  select case when cardinality(names) <= 1 then names[1]
              else array_to_string(names[:cardinality(names) - 1], ', ') || ' and ' || names[cardinality(names)] end
$$;

-- Someone's avatar: the first letter of their name. Hidden from screen readers,
-- since the name is written beside it.
create or replace function internal.avatar(name text) returns text
language sql immutable as $$
  select format('<figure data-variant="avatar" class="small" aria-hidden="true"><abbr>%s</abbr></figure>',
                internal.h(upper(left(name, 1))))
$$;

-- Several people as overlapping avatars, each with their name as a tooltip. The
-- label (plain text, escaped here) is what screen readers hear.
create or replace function internal.avatars(names text[], label text) returns text
language sql immutable as $$
  select format('<figure data-variant="avatar" role="group" class="small" aria-label="%s">%s</figure>',
                internal.h(label),
                string_agg(format('<figure data-variant="avatar" title="%s" aria-hidden="true"><abbr>%s</abbr></figure>',
                                  internal.h(n), internal.h(upper(left(n, 1)))), '' order by i))
    from unnest(names) with ordinality u(n, i)
$$;

-- An error message in a form's message area (sign in, sign up, the admin form).
-- The message is HTML: escape anything the user typed.
create or replace function internal.alert(message text) returns text
language sql immutable as $$
  select format('<div role="alert" data-variant="error" class="mb-4"><p>%s</p></div>', message)
$$;
