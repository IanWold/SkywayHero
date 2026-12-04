-- Suggested edits: what one is about, the form's choices, and the admins' queue.

-- What a suggestion is about, for its form and the queue: a place, a building, the
-- skyway between two buildings, or a review, each linked to its page.
create or replace function internal.suggestion_about(
    business_id bigint,
    building_id bigint,
    to_building_id bigint,
    review_id bigint
)
returns text
language plpgsql stable as $$
declare
    html text;
begin
    if suggestion_about.business_id is not null then
        select internal.tpl(
            template => $html$<span class="vstack gap-1">
    <a href="/places/{{slug}}"><strong>{{name}}</strong></a>
    <span class="hstack gap-2"><small class="text-light">{{{details}}}</small>{{{closed}}}</span>
</span>$html$,

            vals => jsonb_build_object(
                'slug', b.slug,
                'name', b.name,
                'details', internal.place_details(c.name, b.price, bl.name),
                'closed', case when b.deleted_at is not null then internal.badge('Marked closed', 'danger') else '' end
            )
        )
        into html
        from data.businesses b
            join data.categories c on c.id = b.category_id
            join data.buildings bl on bl.id = b.building_id
        where b.id = suggestion_about.business_id;
    elsif suggestion_about.to_building_id is not null then
        select internal.tpl(
            template => $html$<span class="vstack gap-1">
    <strong>The skyway from <a href="/buildings/{{from_slug}}">{{from_name}}</a> to <a href="/buildings/{{to_slug}}">{{to_name}}</a></strong>
    <span class="hstack gap-2"><small class="text-light">{{crossing}}</small>{{{closed}}}</span>
</span>$html$,

            vals => jsonb_build_object(
                'from_slug', a.slug,
                'from_name', a.name,
                'to_slug', o.slug,
                'to_name', o.name,
                'crossing', coalesce(n.crossings, 'Skyway'),
                'closed',
                    case when n.closed_until is not null
                        then internal.badge(internal.closed_label(n.closed_until), 'danger')
                        else ''
                    end
            )
        )
        into html
        from data.buildings a
            join data.buildings o on o.id = suggestion_about.to_building_id
            left join lateral (select * from internal.neighbours(a.id) x where x.building_id = o.id) n on true
        where a.id = suggestion_about.building_id;
    elsif suggestion_about.building_id is not null then
        select internal.tpl(
            template => $html$<span class="vstack gap-1">
    <a href="/buildings/{{slug}}"><strong>{{name}}</strong></a>
    <small class="text-light">{{address}}Skyway on level {{level}}</small>
</span>$html$,

            vals => jsonb_build_object(
                'slug', bl.slug,
                'name', bl.name,
                'address', coalesce(bl.address || ' · ', ''),
                'level', bl.skyway_level
            )
        )
        into html
        from data.buildings bl
        where bl.id = suggestion_about.building_id;
    else
        select internal.tpl(
            template => $html$<span class="vstack gap-1">
    <strong>{{author}}'s review of <a href="/places/{{slug}}">{{place}}</a></strong>
    <span class="hstack gap-2">{{{stars}}} <small class="text-light"><time datetime="{{date}}">{{shown_date}}</time></small>{{{deleted}}}</span>
</span>{{{body}}}$html$,

            vals => jsonb_build_object(
                'author', u.display_name,
                'slug', b.slug,
                'place', b.name,
                'stars', internal.stars(r.rating),
                'date', to_char(r.updated_at, 'YYYY-MM-DD'),
                'shown_date', to_char(r.updated_at at time zone 'America/Chicago', 'Mon FMDD, YYYY'),
                'deleted', case when r.deleted_at is not null then internal.badge('Removed', 'danger') else '' end,
                'body',
                    case when r.body is not null
                        then internal.tpl('<blockquote>{{body}}</blockquote>', jsonb_build_object('body', r.body))
                        else ''
                    end
            )
        )
        into html
        from data.reviews r
            join data.users u on u.id = r.user_id
            join data.businesses b on b.id = r.business_id
        where r.id = suggestion_about.review_id;
    end if;
    return html;
end $$;

-- The choices of what's wrong, as radio buttons, and for a skyway the day it reopens,
-- shown once It's closed is picked (site.css). A review has no choices to make.
create or replace function internal.suggestion_choices(kind text, skyway_closed boolean) returns text
language sql stable as $$
    select case when kind = 'review'
        then '<input type="hidden" name="problem" value="review"><input type="hidden" name="closed_until" value="">'
        else internal.tpl(
            template => $html$<fieldset><legend>What's wrong?</legend>
    <div class="vstack gap-2">{{{choices}}}</div>
</fieldset>
{{{closed_until}}}$html$,

            vals => jsonb_build_object(
                'choices', (
                    select string_agg(
                        internal.tpl(
                            template => '<label><input type="radio" name="problem" value="{{problem}}" required> {{label}}</label>',
                            vals => jsonb_build_object('problem', p.problem, 'label', p.label)
                        ),
                        ''
                        order by p.sort_order
                    )
                    from internal.suggestion_problems(kind, skyway_closed) p
                ),
                'closed_until',
                    case when kind = 'skyway'
                        then internal.tpl(
                            template => $html$<label data-field class="closed-until">Closed until <small class="text-light">(optional)</small>
    <input type="date" name="closed_until" min="{{tomorrow}}">
    <small data-hint>The day it reopens, if you know.</small></label>$html$,

                            vals => jsonb_build_object(
                                'tomorrow', to_char((now() at time zone 'America/Chicago')::date + 1, 'YYYY-MM-DD')
                            )
                        )
                        else '<input type="hidden" name="closed_until" value="">'
                    end
            )
        )
    end
$$;

-- A suggestion in the admins' queue: what it's about, what's wrong, who said so and
-- when, their note, and what an admin can do: apply the change when there's one to
-- apply (or edit the place), mark it done, or reject it.
create or replace function internal.suggestion_row(s data.suggestions, author text) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li>
    {{{about}}}
    <p class="mt-2"><strong>{{problem}}</strong> <small class="text-light">· {{author}}, {{when}}</small></p>
    {{{note}}}
    <p class="hstack gap-2 mt-2">{{{apply}}}{{{edit}}}
        <button class="outline small" hx-post="/rpc/suggestion_done" hx-vals='{{{vals}}}' hx-target="#suggestions">Mark done</button>
        <button class="ghost small" hx-post="/rpc/suggestion_reject" hx-vals='{{{vals}}}' hx-target="#suggestions">Reject</button>
    </p>
</li>$html$,

        vals => jsonb_build_object(
            'about', internal.suggestion_about(s.business_id, s.building_id, s.to_building_id, s.review_id),
            'problem',
                case s.problem
                    when 'closed'
                        then case when s.business_id is not null
                            then 'Closed for good'
                            else internal.closed_label(coalesce(s.closed_until, 'infinity'))
                        end
                    when 'reopened' then 'Open again'
                    when 'hours' then 'Wrong hours'
                    when 'location' then 'Wrong location'
                    when 'other' then 'Something else'
                    when 'review' then 'Reported'
                end,
            'author', author,
            'when', internal.fmt_when(s.created_at),
            'note',
                case when s.note is not null
                    then internal.tpl('<p class="mt-1">{{note}}</p>', jsonb_build_object('note', s.note))
                    else ''
                end,
            'apply',
                case when internal.suggestion_change(s) is not null
                    then internal.tpl(
                        template => $t$<button class="small" hx-post="/rpc/suggestion_apply" hx-vals='{{{vals}}}' hx-target="#suggestions" hx-confirm="{{label}}?">{{label}}</button>$t$,
                        vals => jsonb_build_object(
                            'vals', internal.hx_vals(jsonb_build_object('id', s.id)),
                            'label', internal.suggestion_change(s)
                        )
                    )
                    else ''
                end,
            'edit',
                case when s.business_id is not null and s.problem <> 'closed'
                    then internal.tpl(
                        template => '<a class="button outline small" href="/admin/places/{{slug}}">Edit the place</a>',
                        vals => jsonb_build_object(
                            'slug', (select b.slug from data.businesses b where b.id = s.business_id)
                        )
                    )
                    else ''
                end,
            'vals', internal.hx_vals(jsonb_build_object('id', s.id))
        )
    )
$$;

-- The suggestions waiting for an admin, oldest first.
create or replace function internal.suggestion_queue() returns text
language sql stable as $$
    select coalesce(
        '<ul class="unstyled rows">'
            || string_agg(internal.suggestion_row(s, u.display_name), '' order by s.created_at, s.id)
            || '</ul>',
        '<p class="text-light">Nothing waiting. Suggestions people send show up here.</p>'
    )
    from data.suggestions s
        join data.users u on u.id = s.user_id
    where s.status = 'open'
$$;
