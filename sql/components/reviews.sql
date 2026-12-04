-- The reviews section of a place page.

create or replace function internal.rating_input(selected int) returns text
language sql stable as $$
    -- Highest first in the DOM; CSS shows them in reverse so a checked star lights the ones before it.
    select '<fieldset><legend>Your rating</legend><div class="stars-input">'
        || string_agg(
            internal.tpl(
                template =>
                    '<input type="radio" id="rate-{{n}}" name="rating" value="{{n}}" aria-label="{{n}} {{stars}}" required{{{checked}}}>'
                    '<label for="rate-{{n}}">★</label>',
                vals => jsonb_build_object(
                    'n', n,
                    'stars', internal.plural(n, 'star', 'stars'),
                    'checked', case when n = selected then ' checked' else '' end
                )
            ),
            ''
            order by n desc
        )
        || '</div></fieldset>'
    from generate_series(1, 5) n
$$;

-- A review in a place's list: who wrote it, their stars, when, and what they said,
-- with a link to report it when it isn't yours.
create or replace function internal.review_row(
    id bigint,
    author text,
    rating smallint,
    updated_at timestamptz,
    body text,
    reportable boolean
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li>
    <div class="hstack justify-between">
        <span class="hstack gap-2">
            {{{avatar}}}<strong>{{author}}</strong> {{{stars}}}
            <small class="text-light"><time datetime="{{date}}">{{shown_date}}</time></small>
        </span>
        {{{report}}}
    </div>{{{body}}}
</li>$html$,

        vals => jsonb_build_object(
            'avatar', internal.avatar(author),
            'author', author,
            'stars', internal.stars(rating),
            'date', to_char(updated_at, 'YYYY-MM-DD'),
            'shown_date', to_char(updated_at at time zone 'America/Chicago', 'Mon FMDD, YYYY'),
            'report',
                case when reportable
                    then internal.tpl(
                        template => '<a class="button ghost icon small" href="{{href}}" aria-label="Report {{author}}''s review">{{{flag}}}</a>',
                        vals => jsonb_build_object(
                            'href', internal.suggest_href(review => id),
                            'author', author,
                            'flag', internal.icon('flag')
                        )
                    )
                    else ''
                end,
            'body',
                case when body is not null
                    then internal.tpl('<p class="mt-2">{{body}}</p>', jsonb_build_object('body', body))
                    else ''
                end
        )
    )
$$;

-- A place you reviewed, in My reviews: the place, your stars, when, and what you said.
create or replace function internal.my_review_row(
    slug text,
    name text,
    category text,
    price smallint,
    building text,
    rating smallint,
    updated_at timestamptz,
    body text
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li>
    <div class="hstack justify-between">
        <span class="vstack gap-1">
            <a href="/places/{{slug}}"><strong>{{name}}</strong></a>
            <small class="text-light">{{{details}}}</small>
        </span>
        <span class="hstack gap-2">{{{stars}}} <small class="text-light"><time datetime="{{date}}">{{shown_date}}</time></small></span>
    </div>{{{body}}}
</li>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'details', internal.place_details(category, price, building),
            'stars', internal.stars(rating),
            'date', to_char(updated_at, 'YYYY-MM-DD'),
            'shown_date', to_char(updated_at at time zone 'America/Chicago', 'Mon FMDD, YYYY'),
            'body',
                case when body is not null
                    then internal.tpl('<p class="mt-2">{{body}}</p>', jsonb_build_object('body', body))
                    else ''
                end
        )
    )
$$;

-- The form to rate a place, or change or delete your review of it.
create or replace function internal.review_form(business_id bigint, mine data.reviews) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<form hx-post="/rpc/review_save" hx-target="#reviews" class="card mb-4" autocomplete="off">
    <input type="hidden" name="business_id" value="{{business_id}}">
    {{{rating}}}
    <label data-field>Your review <small class="text-light">(optional)</small>
        <textarea name="body" rows="3" maxlength="2000" placeholder="What did you get? Was it worth the walk?">{{body}}</textarea></label>
    <button type="submit">{{save}}</button>
</form>{{{delete}}}$html$,

        vals => jsonb_build_object(
            'business_id', business_id,
            'rating', internal.rating_input(mine.rating),
            'body', mine.body,
            'save', case when mine.id is null then 'Post review' else 'Update review' end,
            'delete',
                case when mine.id is not null
                    then internal.tpl(
                        template => $html$<p><button class="outline small" data-variant="danger" hx-post="/rpc/review_delete" hx-vals='{{{vals}}}' hx-target="#reviews" hx-confirm="Delete your review?">Delete my review</button></p>$html$,
                        vals => jsonb_build_object('vals', internal.hx_vals(jsonb_build_object('id', mine.id)))
                    )
                    else ''
                end
        )
    )
$$;

create or replace function internal.reviews_section(bid bigint) returns text
language plpgsql stable as $$
declare
    me         bigint := internal.uid();
    mine       data.reviews;
    items      text;
    n          int;
    place_slug text;
begin
    select b.slug into place_slug from data.businesses b where b.id = bid;
    select * into mine from data.live_reviews r where r.business_id = bid and r.user_id = me;

    select
        count(*)::int,
        string_agg(
            internal.review_row(
                id => r.id,
                author => u.display_name,
                rating => r.rating,
                updated_at => r.updated_at,
                body => r.body,
                reportable => r.user_id is distinct from me
            ),
            ''
            order by r.updated_at desc
        )
    into n, items
    from data.live_reviews r
        join data.users u on u.id = r.user_id
    where r.business_id = bid;

    return internal.tpl(
        template => '<h2>Reviews <small class="text-light">({{n}})</small></h2>{{{form}}}{{{reviews}}}',
        vals => jsonb_build_object(
            'n', n,
            'form',
                case when me is null
                    then internal.tpl(
                        template => '<p class="text-light"><small><a href="/login?next={{next}}">Sign in</a> to rate this place.</small></p>',
                        vals => jsonb_build_object('next', internal.urlencode('/places/' || place_slug))
                    )
                    else internal.review_form(bid, mine)
                end,
            'reviews', coalesce(
                '<ul class="unstyled rows">' || items || '</ul>',
                '<p class="text-light">No reviews yet.</p>'
            )
        )
    );
end $$;
