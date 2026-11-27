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

create or replace function internal.stars(r numeric, n int default null) returns text
language sql immutable as $$
  select case
    when r is null then '<span class="muted">No ratings yet</span>'
    else format('<span class="score"><span class="stars" title="%s out of 5">%s<span class="off">%s</span></span> <span class="rating">%s</span>%s</span>',
                r, repeat('★', round(r)::int), repeat('★', 5 - round(r)::int), r,
                case when n is not null then format(' <span class="muted">(%s)</span>', n) else '' end)
  end
$$;

create or replace function internal.price_tag(p smallint) returns text
language sql immutable as $$
  select coalesce(repeat('$', p), '')
$$;

create or replace function internal.slugify(t text) returns text
language sql immutable as $$
  select trim(both '-' from regexp_replace(lower(coalesce(t, '')), '[^a-z0-9]+', '-', 'g'))
$$;
