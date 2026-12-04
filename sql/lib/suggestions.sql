-- Suggested edits: what one is about, what it can report, and the change an admin
-- can apply.

-- What a Suggest an edit link is about (internal.suggest_href): a place, a building,
-- the skyway from one building to another, or someone else's review. kind is null
-- when it's none of those, or no longer there. skyway_closed_until is set when the
-- skyway is closed now, and back is the page the link came from.
create or replace function internal.suggestion_target(
    place text,
    building text,
    to_building text,
    review text,
    out kind text,
    out business_id bigint,
    out building_id bigint,
    out to_building_id bigint,
    out review_id bigint,
    out skyway_closed_until date,
    out back_href text,
    out back_name text
)
language plpgsql stable as $$
begin
    if suggestion_target.place <> '' then
        select 'place', b.id, '/places/' || b.slug, b.name
        into kind, business_id, back_href, back_name
        from data.live_businesses b
        where b.slug = suggestion_target.place;
    elsif suggestion_target.building <> '' and suggestion_target.to_building <> '' then
        select 'skyway', a.id, o.id, n.closed_until, '/buildings/' || a.slug, a.name
        into kind, building_id, to_building_id, skyway_closed_until, back_href, back_name
        from data.buildings a
            cross join lateral internal.neighbours(a.id) n
            join data.buildings o on o.id = n.building_id
        where a.slug = suggestion_target.building and o.slug = suggestion_target.to_building;
    elsif suggestion_target.building <> '' then
        select 'building', bl.id, '/buildings/' || bl.slug, bl.name
        into kind, building_id, back_href, back_name
        from data.buildings bl
        where bl.slug = suggestion_target.building;
    elsif suggestion_target.review ~ '^[0-9]+$' then
        select 'review', r.id, '/places/' || b.slug, b.name
        into kind, review_id, back_href, back_name
        from data.live_reviews r
            join data.live_businesses b on b.id = r.business_id
        where r.id = suggestion_target.review::bigint and r.user_id is distinct from internal.uid();
    end if;
end $$;

-- What can be wrong with each kind of thing, worded for the form. A skyway can be
-- reported open again only while it's closed; a review is just reported.
create or replace function internal.suggestion_problems(kind text, skyway_closed boolean)
returns table (problem text, label text, sort_order int)
language sql immutable as $$
    select p.problem, p.label, p.sort_order
    from (
        values
            ('place',    'closed',   'It''s closed for good',               1),
            ('place',    'hours',    'The hours are wrong',                 2),
            ('place',    'location', 'It''s somewhere else',                3),
            ('building', 'hours',    'The skyway hours are wrong',          2),
            ('building', 'location', 'It''s in the wrong place on the map', 3),
            ('skyway',   'closed',   'It''s closed',                        1),
            ('skyway',   'reopened', 'It''s open again',                    2),
            ('place',    'other',    'Something else',                      9),
            ('building', 'other',    'Something else',                      9),
            ('skyway',   'other',    'Something else',                      9),
            ('review',   'review',   'Report it',                           1)
    ) p(kind, problem, label, sort_order)
    where p.kind = suggestion_problems.kind and (p.problem <> 'reopened' or skyway_closed)
$$;

-- The change an admin can apply for a suggestion, as its button says it: removing a
-- review, closing a place, closing or reopening a skyway. Null when the fix has to be
-- made by hand.
create or replace function internal.suggestion_change(s data.suggestions) returns text
language sql stable as $$
    select case
        when s.problem = 'review' then 'Remove the review'
        when s.problem = 'closed' and s.business_id is not null then 'Mark the place closed'
        when s.problem = 'closed' and s.to_building_id is not null then 'Close the skyway'
        when s.problem = 'reopened' then 'Reopen the skyway'
    end
$$;
