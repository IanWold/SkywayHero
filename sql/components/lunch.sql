-- Lunch plan pieces.

create or replace function internal.status_badge(status text) returns text
language sql stable as $$
    select case status
        when 'open' then internal.badge('Voting', 'success')
        when 'decided' then internal.badge('Decided')
        else internal.badge('Cancelled', 'danger')
    end
$$;

create or replace function internal.walk_options(selected int) returns text
language sql stable as $$
    select string_agg(internal.option(m::text, m || ' min', m = selected), '' order by m)
    from unnest(array[3, 5, 10, 15, 20, 30]) m
$$;

-- An event in a plan's Activity list: when, and what happened.
create or replace function internal.describe_event(e data.events) returns text
language sql stable as $$
    select internal.tpl(
        template =>
            '<li><small><time datetime="{{at}}" class="text-light">{{shown_at}}</time> '
                || case e.type
                    when 'PlanCreated' then '{{who}} started planning'
                    when 'PlanUpdated' then '{{who}} changed the details'
                    when 'ParticipantJoined' then '{{subject}} joined'
                    when 'ParticipantLeft' then '{{subject}} left'
                    when 'ParticipantMoved'
                        then case when x.building is null
                            then '{{subject}} cleared their starting building'
                            else '{{subject}} is starting from {{building}}'
                        end
                    when 'VoteCast' then '{{subject}} voted for {{place}}'
                    when 'VoteWithdrawn' then '{{subject}} took back their vote for {{place}}'
                    when 'PlanDecided' then '{{who}} picked <strong>{{place}}</strong>'
                    when 'PlanReopened' then '{{who}} reopened voting'
                    when 'PlanCancelled' then '{{who}} cancelled the lunch'
                    when 'InviteSent' then '{{who}} invited {{invitee}}'
                    else '{{type}}'
                end
                || '</small></li>',
        vals => jsonb_build_object(
            'at', to_char(e.at, 'YYYY-MM-DD"T"HH24:MI:SSOF'),
            'shown_at', to_char(e.at at time zone 'America/Chicago', 'Dy FMHH12:MI AM'),
            'who', x.who,
            'subject', x.subject,
            'place', x.place,
            'building', x.building,
            'invitee', coalesce(x.subject, e.payload ->> 'email'),
            'type', e.type
        )
    )
    from (
        select
            coalesce((select u.username from data.users u where u.id = e.actor::bigint), 'Someone') as who,
            (select u.username from data.users u where u.id = (e.payload ->> 'user_id')::bigint) as subject,
            (select b.name from data.businesses b where b.id = (e.payload ->> 'business_id')::bigint) as place,
            (select b.name from data.buildings b where b.id = (e.payload ->> 'start_building_id')::bigint) as building
    ) x
$$;

-- A plan in your list of lunches: title, when (and where, once decided), who's
-- coming and its status.
create or replace function internal.plan_row(p data.lunch_plans) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li class="hstack justify-between">
    <span class="vstack gap-1">
        <a href="/lunch/{{code}}"><strong>{{title}}</strong></a>
        <small class="text-light">{{when}}{{place}}</small>
    </span>
    <span class="hstack gap-2">{{{people}}}{{{status}}}</span>
</li>$html$,

        vals => jsonb_build_object(
            'code', p.code,
            'title', p.title,
            'when', internal.fmt_when(p.lunch_at),
            'place', coalesce((select ' · ' || b.name from data.businesses b where b.id = p.decided_business_id), ''),
            'people', internal.avatars(
                names => people.names,
                label => concat(
                    cardinality(people.names),
                    ' ',
                    internal.plural(cardinality(people.names), 'person', 'people'),
                    ': ',
                    internal.and_list(people.names)
                )
            ),
            'status', internal.status_badge(p.status)
        )
    )
    from (
        select array_agg(u.username order by lp.joined_at) as names
        from data.lunch_participants lp
            join data.users u on u.id = lp.user_id
        where lp.plan_id = p.id
    ) people
$$;

-- When a plan is, the walking limit and who organized it.
create or replace function internal.plan_meta(p data.lunch_plans) returns text
language sql stable as $$
    select internal.tpl(
        template => '<p class="text-light">{{when}} · walk up to {{minutes}} min · organized by {{organizer}}</p>',
        vals => jsonb_build_object(
            'when', internal.fmt_when(p.lunch_at),
            'minutes', p.max_walk_minutes,
            'organizer', (select u.username from data.users u where u.id = p.owner_id)
        )
    )
$$;

-- A plan's details as a form, in its header (internal.plan_head while editing).
create or replace function internal.plan_edit_form(p data.lunch_plans) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<form class="plan-edit" hx-post="/rpc/lunch_update" hx-target="#plan" autocomplete="off">
    <input type="hidden" name="code" value="{{code}}">
    <input type="hidden" name="version" value="{{version}}">
    <input name="title" value="{{title}}" required maxlength="80" aria-label="Title" class="mb-4">
    <div class="row">
        <label data-field class="col-3">Day <input type="date" name="day" value="{{day}}" required></label>
        <label data-field class="col-3">Time <input type="time" name="lunch_time" value="{{time}}" step="300" required></label>
        <label data-field class="col-3">Walk at most <select name="max_walk">{{{walk_options}}}</select></label>
    </div>
    <div class="hstack">
        <button type="submit">Save</button>
        <button type="button" class="outline" hx-get="/rpc/lunch_body?code={{code}}" hx-target="#plan">Cancel</button>
    </div>
</form>$html$,

        vals => jsonb_build_object(
            'code', p.code,
            'version', p.version,
            'title', p.title,
            'day', to_char(p.lunch_at at time zone 'America/Chicago', 'YYYY-MM-DD'),
            'time', to_char(p.lunch_at at time zone 'America/Chicago', 'HH24:MI'),
            'walk_options', internal.walk_options(p.max_walk_minutes)
        )
    )
$$;

-- The top of a plan: its status, title and details, and the invite link. Anyone
-- who has joined can edit the details, until the lunch is cancelled: the pencil
-- swaps this header for the same header with a form in it (api.lunch_edit), and
-- Save (api.lunch_update) or Cancel brings back the whole plan.
create or replace function internal.plan_head(p data.lunch_plans, editing boolean default false) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<header class="mb-6">
    <p class="hstack gap-2 mb-2"><small class="text-light">Lunch plan</small> {{{status}}}</p>
    {{{title}}}
    <p class="hstack gap-2{{invite_class}}"><small class="text-light">Invite link</small> <code>/lunch/{{code}}</code>
        <button class="outline small" data-copy-path="/lunch/{{code}}">Copy</button></p>
</header>$html$,

        vals => jsonb_build_object(
            'status', internal.status_badge(p.status),
            'title',
                case
                    when editing then internal.plan_edit_form(p)
                    when p.status = 'cancelled'
                        then internal.tpl(
                            template => $html$<h1 class="mt-2">{{title}}</h1>
{{{meta}}}$html$,
                            vals => jsonb_build_object('title', p.title, 'meta', internal.plan_meta(p))
                        )
                    else internal.tpl(
                        template => $html$<div class="hstack gap-2 mt-2 mb-6"><h1>{{title}}</h1><button class="ghost icon" hx-get="/rpc/lunch_edit?code={{code}}" hx-target="closest header" hx-swap="outerHTML" aria-label="Edit details">{{{icon}}}</button></div>
{{{meta}}}$html$,
                        vals => jsonb_build_object(
                            'title', p.title,
                            'code', p.code,
                            'icon', internal.icon('edit'),
                            'meta', internal.plan_meta(p)
                        )
                    )
                end,
            'invite_class', case when editing then ' mt-6' else '' end,
            'code', p.code
        )
    )
$$;

-- The pieces of a plan's live part (api.lunch_body), which runs the queries and
-- passes each piece plain values.

-- Someone in Who's coming. You get a menu to change the building you start from;
-- everyone else shows theirs.
create or replace function internal.participant_row(
    plan_code text,
    name text,
    is_me boolean,
    is_organizer boolean,
    start_building_id bigint,
    start_building text
)
returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case when is_me
                then $html$
<li class="hstack">{{{avatar}}}<span><strong>You</strong>{{{organizer}}}</span>
    <fieldset class="group w-100">
        <label for="lunch-start">from</label>
        <select id="lunch-start" name="building_id" hx-post="/rpc/lunch_set_start" hx-vals='{{{vals}}}' hx-trigger="change" hx-target="#plan">{{{buildings}}}</select>
    </fieldset>
</li>$html$
                else $html$
<li class="hstack">{{{avatar}}}
    <span class="vstack gap-1">
        <span><strong>{{name}}</strong>{{{organizer}}}</span>
        <small class="text-light">{{start}}</small>
    </span>
</li>$html$
            end,

        vals => jsonb_build_object(
            'avatar', internal.avatar(name),
            'name', name,
            'organizer', case when is_organizer then ' <small class="text-light">organizer</small>' else '' end,
            'start', coalesce('from ' || start_building, 'start not set'),
            'vals', internal.hx_vals(jsonb_build_object('code', plan_code)),
            'buildings', case when is_me then internal.building_options(start_building_id, 'Choose where you start') end
        )
    )
$$;

-- Vote for a place, or take your vote back (the button is pressed while it's yours).
create or replace function internal.vote_button(plan_code text, business_id bigint, mine boolean) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<button class="{{class}}" aria-pressed="{{mine}}" hx-post="/rpc/lunch_vote" hx-target="#plan" hx-vals='{{{vals}}}'>{{label}}</button>$html$,
        vals => jsonb_build_object(
            'class', case when mine then 'small' else 'outline small' end,
            'mine', mine,
            'vals', internal.hx_vals(jsonb_build_object('code', plan_code, 'business_id', business_id)),
            'label', case when mine then 'Voted' else 'Vote' end
        )
    )
$$;

-- The organizer picks the place for everyone.
create or replace function internal.pick_button(plan_code text, business_id bigint, name text) returns text
language sql stable as $$
    select internal.tpl(
        template => $html$<button class="outline small" hx-post="/rpc/lunch_decide" hx-target="#plan" hx-vals='{{{vals}}}' hx-confirm="Pick {{name}} for everyone?">Pick</button>$html$,
        vals => jsonb_build_object(
            'vals', internal.hx_vals(jsonb_build_object('code', plan_code, 'business_id', business_id)),
            'name', name
        )
    )
$$;

-- A place in Where to?: what and where it is, the longest walk anyone has to it, its
-- rating, who voted for it, and Vote (and Pick, for the organizer). A place someone
-- voted for that's too far for someone (no max_seconds) says so.
create or replace function internal.suggestion_row(
    plan_code text,
    business_id bigint,
    slug text,
    name text,
    category text,
    price smallint,
    building text,
    max_seconds int,
    avg_rating numeric,
    voters text[],
    mine boolean,
    can_pick boolean
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li class="hstack justify-between">
    <span class="vstack gap-1">
        <a href="/places/{{slug}}"><strong>{{name}}</strong></a>
        <small class="text-light">{{{details}}}</small>
        <small class="hstack gap-2">{{{walk}}} · {{{stars}}}</small>
    </span>
    <span class="hstack gap-2">
        <small class="text-light"><strong>{{votes}}</strong> {{votes_word}}</small>{{{voters}}}
        {{{vote_button}}}
        {{{pick_button}}}
    </span>
</li>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'details', internal.place_details(category, price, building),
            'walk',
                case when max_seconds is null
                    then '<span class="text-light">Too far for someone</span>'
                    else internal.badge(internal.fmt_walk(max_seconds) || ' longest walk', 'secondary')
                end,
            'stars', internal.stars(avg_rating),
            'votes', coalesce(cardinality(voters), 0),
            'votes_word', internal.plural(coalesce(cardinality(voters), 0), 'vote', 'votes'),
            'voters',
                case when voters is not null
                    then internal.avatars(voters, 'Votes from ' || internal.and_list(voters))
                    else ''
                end,
            'vote_button', internal.vote_button(plan_code, business_id, mine),
            'pick_button', case when can_pick then internal.pick_button(plan_code, business_id, name) else '' end
        )
    )
$$;

-- An open plan's Where to? card: the suggestions (list items), or why there are none.
create or replace function internal.where_to_card(max_walk int, items_html text, n_started int) returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case
                when items_html is not null
                    then $html$
<section class="card">
    <h2>Where to? <small class="text-light">within {{max_walk}} min of everyone</small></h2>
    <p class="text-light"><small>Fairest walks first: ranked by votes, then by the longest walk anyone has.</small></p>
    <ul class="unstyled rows">{{{items}}}</ul>
</section>$html$
                when n_started = 0
                    then '<section class="card"><h2>Where to?</h2><p class="text-light">Set where you''re starting from, and suggestions appear here.</p></section>'
                else '<section class="card"><h2>Where to?</h2><p class="text-light">Nothing is within {{max_walk}} minutes of everyone. '
                    'To allow a longer walk, edit the details at the top.</p></section>'
            end,

        vals => jsonb_build_object('max_walk', max_walk, 'items', items_html)
    )
$$;

-- Someone's walk to the place a plan decided on, with a link to the route.
create or replace function internal.walk_there_row(
    name text,
    start_slug text,
    start_building text,
    dest_slug text,
    seconds int
)
returns text
language sql stable as $$
    select internal.tpl(
        template =>
            '<li class="hstack gap-2">{{{avatar}}}<span><strong>{{name}}</strong> '
                || case
                    when start_slug is null then '<span class="text-light">hasn''t set a start</span>'
                    when seconds is null then '<span class="text-light">no skyway route from {{start}}</span>'
                    else '{{walk}} from {{start}} · <a href="/route?start={{start_slug}}&amp;dest={{dest_slug}}">route</a>'
                end
                || '</span></li>',
        vals => jsonb_build_object(
            'avatar', internal.avatar(name),
            'name', name,
            'start', start_building,
            'walk', internal.fmt_walk(seconds),
            'start_slug', start_slug,
            'dest_slug', dest_slug
        )
    )
$$;

-- A decided plan's card: where we're going, everyone's walk there (list items), and
-- Reopen voting for the organizer.
create or replace function internal.decision_card(
    plan_code text,
    can_reopen boolean,
    slug text,
    name text,
    category text,
    building_slug text,
    building text,
    walks_html text
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<section class="card">
    <p class="hstack gap-2 mb-2"><small class="text-light">We're going to</small></p>
    <h2 class="mt-2"><a href="/places/{{slug}}">{{name}}</a></h2>
    <p class="text-light">{{category}} · in <a href="/buildings/{{building_slug}}">{{building}}</a></p>
    <ul class="unstyled vstack gap-2">{{{walks}}}</ul>
    {{{reopen}}}
</section>$html$,

        vals => jsonb_build_object(
            'slug', slug,
            'name', name,
            'category', category,
            'building_slug', building_slug,
            'building', building,
            'walks', walks_html,
            'reopen',
                case when can_reopen
                    then internal.tpl(
                        template => $html$<button class="outline small" hx-post="/rpc/lunch_reopen" hx-target="#plan" hx-vals='{{{vals}}}'>Reopen voting</button>$html$,
                        vals => jsonb_build_object('vals', internal.hx_vals(jsonb_build_object('code', plan_code)))
                    )
                    else ''
                end
        )
    )
$$;

-- The Who's coming card: everyone in the plan (list items), who hasn't set where
-- they start, and the form to invite someone by username or email. As you type, the
-- usernames that match show under the box (api.lunch_invite_matches).
create or replace function internal.whos_coming_card(
    plan_code text,
    n_people int,
    people_html text,
    missing text[],
    invited text[]
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<section class="card">
    <h2>Who's coming <small class="text-light">({{n_people}})</small></h2>
    <ul class="unstyled vstack">{{{people}}}</ul>
    {{{missing}}}
    <form class="mt-4" hx-post="/rpc/lunch_invite" hx-target="#plan" autocomplete="off">
        <input type="hidden" name="code" value="{{code}}">
        <fieldset class="group">
            <input id="invitee" name="invitee" placeholder="Username or email" required aria-label="Username or email to invite"
                autocapitalize="none" spellcheck="false" aria-controls="invitee-matches"
                hx-get="/rpc/lunch_invite_matches" hx-vals='{{{vals}}}' hx-trigger="input changed delay:150ms" hx-sync="this:replace" hx-target="#invitee-matches">
            <button type="submit">Invite</button>
        </fieldset>
        <div id="invitee-matches" class="suggestions" tabindex="-1"></div>
    </form>{{{invited}}}
</section>$html$,

        vals => jsonb_build_object(
            'n_people', n_people,
            'people', people_html,
            'missing',
                case when missing is not null
                    then internal.tpl(
                        template => '<p class="text-light"><small>{{names}} {{verb}} set a starting building yet, so suggestions don''t count them.</small></p>',
                        vals => jsonb_build_object(
                            'names', array_to_string(missing, ', '),
                            'verb', internal.plural(cardinality(missing), 'hasn''t', 'haven''t')
                        )
                    )
                    else ''
                end,
            'code', plan_code,
            'vals', internal.hx_vals(jsonb_build_object('code', plan_code)),
            'invited',
                case when invited is not null
                    then internal.tpl(
                        template => '<p class="text-light"><small>Invited: {{names}}</small></p>',
                        vals => jsonb_build_object('names', array_to_string(invited, ', '))
                    )
                    else ''
                end
        )
    )
$$;

-- The usernames that match what's typed in the invite box, in the list under it (nothing
-- when none match). Picking one fills the box (static/app.js).
create or replace function internal.invite_suggestions(usernames text[]) returns text
language sql stable as $$
    select
        case when usernames is not null
            then internal.tpl(
                template => '<ul class="unstyled" aria-label="Matching usernames">{{{items}}}</ul>',
                vals => jsonb_build_object(
                    'items', (
                        select string_agg(
                            internal.tpl(
                                template => '<li><button type="button" class="ghost small" data-fill="{{name}}">{{{avatar}}} {{name}}</button></li>',
                                vals => jsonb_build_object('name', n.name, 'avatar', internal.avatar(n.name))
                            ),
                            ''
                            order by n.ord
                        )
                        from unnest(usernames) with ordinality n(name, ord)
                    )
                )
            )
            else ''
        end
$$;

-- At the foot of a plan: the organizer can cancel it, anyone else can leave.
create or replace function internal.cancel_or_leave_button(plan_code text, is_owner boolean) returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case
                when is_owner then $html$<button class="outline small" data-variant="danger" hx-post="/rpc/lunch_cancel" hx-target="#plan" hx-vals='{{{vals}}}' hx-confirm="Cancel this lunch for everyone?">Cancel lunch</button>$html$
                else $html$<button class="outline small" data-variant="danger" hx-post="/rpc/lunch_leave" hx-vals='{{{vals}}}' hx-confirm="Leave this lunch?">Leave this lunch</button>$html$
            end,
        vals => jsonb_build_object('vals', internal.hx_vals(jsonb_build_object('code', plan_code)))
    )
$$;
