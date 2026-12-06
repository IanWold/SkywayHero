-- Templates, escaping, URLs and small pieces of markup.

-- Escape text for HTML. Templates (internal.tpl) do this for every {{name}}, so
-- pages and components don't call it themselves.
create or replace function internal.h(t text) returns text
language sql immutable as $$
    select replace(replace(replace(replace(replace(t, '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;')
$$;

-- Fill in a template, the way every page and component makes its markup:
--   internal.tpl('<a href="/places/{{slug}}">{{name}}</a>{{{badge}}}',
--                jsonb_build_object('slug', b.slug, 'name', b.name, 'badge', internal.badge(...)))
-- {{name}} is the value escaped, {{{name}}} the value as it is (markup another
-- component made). A null value is an empty string, and a name missing from vals
-- is an error. Values are never searched for placeholders, so text that contains
-- {{ is safe. jsonb writes booleans as true and false; format dates with to_char.
-- Cost 10 tells the planner a call is cheap (a few microseconds). At the default,
-- 100, the map's query looked expensive enough for JIT compilation, which took ten
-- times longer than the query.
create or replace function internal.tpl(template text, vals jsonb) returns text
language plpgsql immutable cost 10 as $$
declare
    parts text[] := string_to_array(template, '{{');
    out   text := coalesce(parts[1], '');
    part  text;
    raw   boolean;
    stop  int;
    v     jsonb;
begin
    for i in 2 .. cardinality(parts) loop
        part := parts[i];
        raw := starts_with(part, '{');
        if raw then
            part := substr(part, 2);
            stop := strpos(part, '}}}');
        else
            stop := strpos(part, '}}');
        end if;
        if stop = 0 then
            raise exception 'internal.tpl: {{ without }} in "%"', left(template, 80);
        end if;
        v := vals -> left(part, stop - 1);
        if v is null then
            raise exception 'internal.tpl: no value for {{%}} in "%"', left(part, stop - 1), left(template, 80);
        end if;
        out := out || coalesce(case when raw then v #>> '{}' else internal.h(v #>> '{}') end, '')
            || substr(part, stop + case when raw then 3 else 2 end);
    end loop;
    return out;
end $$;

create or replace function internal.urlencode(t text) returns text
language sql immutable as $$
    select coalesce(
        string_agg(
            case when b between 48 and 57 or b between 65 and 90 or b between 97 and 122 or b in (45, 46, 95, 126)
                then chr(b)
                else '%' || upper(lpad(to_hex(b), 2, '0'))
            end,
            ''
            order by i
        ),
        ''
    )
    from (select convert_to(coalesce(t, ''), 'UTF8') as bytes) s,
        generate_series(0, length(s.bytes) - 1) i,
        lateral (select get_byte(s.bytes, i) as b) x
$$;

-- Only same-site paths are allowed as a post-login redirect.
create or replace function internal.safe_next(next text) returns text
language sql immutable as $$
    select case when next = '/' or next ~ '^/[^/\\]' then next else '/' end
$$;

-- The Suggest an edit form for a place, a building, the skyway from one building to
-- another, or a review.
create or replace function internal.suggest_href(
    place text default null,
    building text default null,
    to_building text default null,
    review bigint default null
)
returns text
language sql immutable as $$
    select '/suggest?' || concat_ws(
        '&',
        'place=' || nullif(internal.urlencode(place), ''),
        'building=' || nullif(internal.urlencode(building), ''),
        'to_building=' || nullif(internal.urlencode(to_building), ''),
        'review=' || review
    )
$$;

create or replace function internal.safe_url(u text) returns text
language sql immutable as $$
    select case when u ~* '^https?://[^\s"<>]+$' then u end
$$;

-- The value of an hx-vals attribute (the values htmx adds to a request), as JSON
-- escaped for a single-quoted attribute so its double quotes stay readable. Put it
-- in a template as hx-vals='{{{vals}}}'.
create or replace function internal.hx_vals(vals jsonb) returns text
language sql immutable as $$
    select replace(replace(vals::text, '&', '&amp;'), '''', '&#39;')
$$;

-- Small pieces of markup used across pages. Like every component, they take plain
-- text, and their templates escape it; a parameter ending in _html is markup.
-- Components are `stable`, not `immutable`: jsonb_build_object is stable, and
-- Postgres only inlines a function into its caller when the volatility matches,
-- which saves a function call per use.

-- A badge: secondary for walking times; success, warning or danger for states.
create or replace function internal.badge(label text, variant text default null) returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case when variant is null
                then '<span class="badge">{{label}}</span>'
                else '<span class="badge" data-variant="{{variant}}">{{label}}</span>'
            end,
        vals => jsonb_build_object('label', label, 'variant', variant)
    )
$$;

-- An option in a select menu.
create or replace function internal.option(value text, label text, selected boolean default false) returns text
language sql stable as $$
    select internal.tpl(
        template => '<option value="{{value}}"{{{selected}}}>{{label}}</option>',
        vals => jsonb_build_object(
            'value', value,
            'label', label,
            'selected', case when selected then ' selected' else '' end
        )
    )
$$;

-- An icon (Lucide-style line drawing), hidden from screen readers: the button or
-- link around it carries the label. Close and edit are a size up.
create or replace function internal.icon(name text) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<svg width="{{size}}" height="{{size}}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">{{{paths}}}</svg>$html$,
        vals => jsonb_build_object(
            'size', case when name in ('close', 'edit') then 18 else 16 end,
            'paths',
                case name
                    when 'search' then '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>'
                    when 'route' then '<path d="M8 21v-8a3 3 0 0 1 3-3h9"/><path d="m16 6 4 4-4 4"/>'
                    when 'close' then '<path d="M18 6 6 18M6 6l12 12"/>'
                    when 'edit' then '<path d="M21.17 6.81a1 1 0 0 0-3.99-3.99L3.84 16.17a2 2 0 0 0-.5.83l-1.32 4.35a.5.5 0 0 0 .62.62l4.35-1.32a2 2 0 0 0 .83-.5z"/><path d="m15 5 4 4"/>'
                    when 'zoom-in' then '<path d="M12 5v14M5 12h14"/>'
                    when 'zoom-out' then '<path d="M5 12h14"/>'
                    when 'flag' then '<path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1zM4 22v-7"/>'
                    when 'alert' then '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9v4M12 17h.01"/>'
                    when 'restaurants' then '<path d="M6 3v5a2 2 0 0 0 4 0V3M8 10v11M17 21V3c-2 1.5-3 4-3 7v3h3"/>'
                    when 'cafes' then '<path d="M4 9h12v5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5z"/><path d="M16 11h1.5a2.5 2.5 0 0 1 0 5H16M8 3v3M12 3v3"/>'
                    when 'landmarks' then '<path d="m3 9 9-5 9 5z"/><path d="M6 12v6M10 12v6M14 12v6M18 12v6M3 21h18"/>'
                    when 'shops' then '<path d="M5 8h14l-1 13H6z"/><path d="M9 11V6a3 3 0 0 1 6 0v5"/>'
                    when 'services' then '<circle cx="6" cy="6" r="3"/><circle cx="6" cy="18" r="3"/><path d="M8.6 7.6 20 19M8.6 16.4 20 5"/>'
                    when 'hotels' then '<path d="M3 19V6M3 15h18v4M21 15v-3a3 3 0 0 0-3-3h-8v6"/><circle cx="7" cy="12" r="1.5"/>'
                end
        )
    )
$$;

-- Names as a sentence: "Alice", "Alice and Bob", "Alice, Bob and Carol". Not escaped.
create or replace function internal.and_list(names text[]) returns text
language sql immutable as $$
    select case when cardinality(names) <= 1
        then names[1]
        else array_to_string(names[:cardinality(names) - 1], ', ') || ' and ' || names[cardinality(names)]
    end
$$;

-- The same with "or": "vegan", "vegan or halal", "vegan, halal or kosher". Not escaped.
create or replace function internal.or_list(words text[]) returns text
language sql immutable as $$
    select case when cardinality(words) <= 1
        then words[1]
        else array_to_string(words[:cardinality(words) - 1], ', ') || ' or ' || words[cardinality(words)]
    end
$$;

-- The word for a count: plural(1, 'place', 'places') is 'place', and 'places' for any other count.
create or replace function internal.plural(n bigint, one text, many text) returns text
language sql immutable as $$
    select case when n = 1 then one else many end
$$;

-- Someone's avatar: the first letter of their name. Hidden from screen readers,
-- since the name is written beside it.
create or replace function internal.avatar(name text) returns text
language sql stable as $$
    select internal.tpl(
        template => '<figure data-variant="avatar" class="small" aria-hidden="true"><abbr>{{initial}}</abbr></figure>',
        vals => jsonb_build_object('initial', upper(left(name, 1)))
    )
$$;

-- Several people as overlapping avatars, each showing their initial. The label is
-- what screen readers hear.
create or replace function internal.avatars(names text[], label text) returns text
language sql stable as $$
    select internal.tpl(
        template => '<figure data-variant="avatar" role="group" class="small" aria-label="{{label}}">{{{avatars}}}</figure>',
        vals => jsonb_build_object(
            'label', label,
            'avatars', string_agg(
                internal.tpl(
                    template => '<figure data-variant="avatar" aria-hidden="true"><abbr>{{initial}}</abbr></figure>',
                    vals => jsonb_build_object('initial', upper(left(n, 1)))
                ),
                ''
                order by i
            )
        )
    )
    from unnest(names) with ordinality u(n, i)
$$;

-- An error message in a form's message area (sign in, sign up, the admin form).
-- The message is markup: escape anything the user typed.
create or replace function internal.alert(message text) returns text
language sql stable as $$
    select internal.tpl(
        template => '<div role="alert" data-variant="error" class="mb-4"><p>{{{message}}}</p></div>',
        vals => jsonb_build_object('message', message)
    )
$$;
