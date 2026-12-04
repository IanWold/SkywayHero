-- GET /reviews  The places you've reviewed, newest first.

create or replace function api.reviews() returns api."text/html"
language plpgsql stable as $$
declare
    n     int;
    items text;
begin
    if internal.uid() is null then
        return internal.page('My reviews', internal.login_prompt('see your reviews', '/reviews'));
    end if;

    select
        count(*)::int,
        string_agg(
            internal.my_review_row(
                slug => b.slug,
                name => b.name,
                category => c.name,
                price => b.price,
                building => bl.name,
                rating => r.rating,
                updated_at => r.updated_at,
                body => r.body
            ),
            ''
            order by r.updated_at desc
        )
    into n, items
    from data.live_reviews r
        join data.live_businesses b on b.id = r.business_id
        join data.categories c on c.id = b.category_id
        join data.buildings bl on bl.id = b.building_id
    where r.user_id = internal.uid();

    return internal.page(
        title => 'My reviews',
        body => internal.tpl(
            template => $html$
<header class="mb-6">
    <h1>My reviews</h1>
    <p class="text-light">{{summary}}</p>
</header>
{{{reviews}}}$html$,

            vals => jsonb_build_object(
                'summary',
                    case when n = 0
                        then 'You haven''t reviewed any places yet. Open a place to rate it.'
                        else 'You''ve reviewed ' || n || ' ' || internal.plural(n, 'place', 'places')
                            || '. To change or delete a review, open the place.'
                    end,
                'reviews', coalesce('<ul class="unstyled rows">' || items || '</ul>', '')
            )
        )
    );
end $$;
