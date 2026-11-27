-- The reviews section of a place page.

create or replace function internal.rating_input(selected int) returns text
language sql immutable as $$
  -- Highest first in the DOM; CSS shows them in reverse so a checked star lights the ones before it.
  select '<fieldset class="rate"><legend>Your rating</legend><div class="stars-input">' ||
         string_agg(format('<input type="radio" id="rate-%1$s" name="rating" value="%1$s" required%2$s>'
                           '<label for="rate-%1$s" title="%1$s star%3$s">★</label>',
                           n, case when n = selected then ' checked' else '' end,
                           case when n > 1 then 's' else '' end), '' order by n desc) ||
         '</div></fieldset>'
    from generate_series(1, 5) n
$$;

create or replace function internal.reviews_section(bid bigint) returns text
language plpgsql stable as $$
declare
  me     bigint := internal.uid();
  mine   data.reviews;
  items  text;
  n      int;
  place_slug text;
  form   text;
begin
  select b.slug into place_slug from data.businesses b where b.id = bid;
  select * into mine from data.live_reviews r where r.business_id = bid and r.user_id = me;

  select count(*)::int,
         string_agg(format(
           '<li><div class="review-head">%s <strong>%s</strong> <time datetime="%s">%s</time></div>%s</li>',
           internal.stars(r.rating), internal.h(u.display_name),
           to_char(r.updated_at, 'YYYY-MM-DD'),
           to_char(r.updated_at at time zone 'America/Chicago', 'Mon FMDD, YYYY'),
           coalesce('<p>' || internal.h(r.body) || '</p>', '')),
           '' order by r.updated_at desc)
    into n, items
    from data.live_reviews r
    join data.users u on u.id = r.user_id
   where r.business_id = bid;

  if me is null then
    form := format('<p class="hint"><a href="/login?next=%s">Sign in</a> to rate this place.</p>',
                   internal.urlencode('/places/' || place_slug));
  else
    form := format($html$
<form hx-post="/rpc/review_save" hx-target="#reviews" class="review-form card">
  <input type="hidden" name="business_id" value="%s">
  %s
  <label>Your review <span class="muted small">(optional)</span>
    <textarea name="body" rows="3" maxlength="2000" placeholder="What did you get? Was it worth the walk?">%s</textarea></label>
  <button type="submit">%s</button>
</form>%s$html$,
      bid,
      internal.rating_input(mine.rating),
      internal.h(mine.body),
      case when mine.id is null then 'Post review' else 'Update review' end,
      case when mine.id is null then ''
           else format('<button class="linklike danger" hx-post="/rpc/review_delete" hx-vals=''{"id": %s}'' '
                       'hx-target="#reviews" hx-confirm="Delete your review?">Delete my review</button>', mine.id) end);
  end if;

  return format('<h2>Reviews <span class="muted">(%s)</span></h2>%s%s',
                n, form,
                coalesce('<ul class="review-list">' || items || '</ul>', '<p class="empty">No reviews yet.</p>'));
end $$;
