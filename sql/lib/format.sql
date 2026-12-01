-- Formatting for display.

create or replace function internal.fmt_when(ts timestamptz) returns text
language sql stable as $$
  select to_char(ts at time zone 'America/Chicago', 'Dy, Mon FMDD "at" FMHH12:MI AM')
$$;

create or replace function internal.fmt_walk(seconds int) returns text
language sql immutable as $$
  select case when seconds is null then ''
              when seconds < 30 then 'under 1 min'
              else round(seconds / 60.0)::int || ' min' end
$$;

-- A count with thousands separators: 12,345.
create or replace function internal.fmt_count(n bigint) returns text
language sql immutable as $$
  select to_char(n, 'FM999,999,999,990')
$$;

-- Five stars, the rating's worth lit.
create or replace function internal.star_row(r numeric, title text) returns text
language sql immutable as $$
  select format('<span class="stars" role="img" aria-label="%s">%s<span class="off">%s</span></span>',
                internal.h(title), repeat('★', round(r)::int), repeat('★', 5 - round(r)::int))
$$;

-- An average rating (or one person's) as stars and a number, with the count of
-- ratings when given.
create or replace function internal.stars(r numeric, n int default null) returns text
language sql immutable as $$
  select case
    when r is null then '<span class="score text-light">No ratings yet</span>'
    else format('<span class="score">%s <strong>%s</strong>%s</span>',
                internal.star_row(r, format('%s out of 5', r)), r,
                case when n is not null then format(' <span class="text-light">(%s)</span>', n) else '' end)
  end
$$;

-- Your own rating, under the average in lists of places.
create or replace function internal.my_stars(r numeric) returns text
language sql immutable as $$
  select format('<span class="mine"><small class="text-light">You</small> %s</span>',
                internal.star_row(r, format('Your rating: %s out of 5', r)))
$$;

create or replace function internal.price_tag(p smallint) returns text
language sql immutable as $$
  select coalesce(repeat('$', p), '')
$$;

create or replace function internal.slugify(t text) returns text
language sql immutable as $$
  select trim(both '-' from regexp_replace(lower(coalesce(t, '')), '[^a-z0-9]+', '-', 'g'))
$$;
