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

-- The places an organizer can pick when starting a lunch: the restaurants and cafes, by
-- category, each with its building.
create or replace function internal.lunch_place_options() returns text
language sql stable as $$
    select internal.option('', 'Choose a place') || coalesce(string_agg(g.html, '' order by g.ord, g.name), '')
    from (
        select
            k.ord,
            c.name,
            internal.tpl(
                template => '<optgroup label="{{label}}">{{{options}}}</optgroup>',
                vals => jsonb_build_object(
                    'label', c.name,
                    'options', string_agg(internal.option(b.id::text, b.name || ' · ' || bl.name), '' order by b.name)
                )
            ) as html
        from data.categories c
            join internal.kinds() k on k.slug = c.kind
            join data.live_businesses b on b.category_id = c.id
            join data.buildings bl on bl.id = b.building_id
        where c.kind in ('restaurants', 'cafes')
        group by k.ord, c.id, c.name
    ) g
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
                    when 'PlanReopened' then '{{who}} reopened the choice of place'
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

-- Someone in Who's coming. You get menus to change the building you start from and, while
-- the plan is open, what you're in the mood for and the most you want to spend; everyone
-- else shows only where they start (what they'd like stays private). Both menus go in one request,
-- and a change while the last one is on its way replaces it: its answer would swap in a new
-- form, and htmx would drop the second change.
create or replace function internal.participant_row(
    plan_code text,
    name text,
    is_me boolean,
    is_organizer boolean,
    start_building_id bigint,
    start_building text,
    cuisine_id bigint,
    budget smallint,
    ask_preferences boolean
)
returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case when is_me
                then $html$
<li class="vstack gap-2">
    <div class="hstack">{{{avatar}}}<span><strong>You</strong>{{{organizer}}}</span>
        <fieldset class="group w-100">
            <label for="lunch-start">from</label>
            <select id="lunch-start" name="building_id" hx-post="/rpc/lunch_set_start" hx-vals='{{{vals}}}' hx-trigger="change" hx-target="#plan">{{{buildings}}}</select>
        </fieldset>
    </div>{{{preferences}}}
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
            'buildings', case when is_me then internal.building_options(start_building_id, 'Choose where you start') end,
            'preferences',
                case when is_me and ask_preferences
                    then internal.tpl(
                        template => $html$
    <form class="hstack preferences" hx-post="/rpc/lunch_set_preferences" hx-trigger="change" hx-sync="this:replace" hx-target="#plan">
        <input type="hidden" name="code" value="{{code}}">
        <fieldset class="group">
            <label for="lunch-cuisine">In the mood for</label>
            <select id="lunch-cuisine" name="cuisine">{{{cuisines}}}</select>
        </fieldset>
        <fieldset class="group">
            <label for="lunch-budget">Budget</label>
            <select id="lunch-budget" name="budget">{{{budgets}}}</select>
        </fieldset>
    </form>$html$,

                        vals => jsonb_build_object(
                            'code', plan_code,
                            'cuisines', internal.cuisine_options(cuisine_id),
                            'budgets', internal.budget_options(budget)
                        )
                    )
                    else ''
                end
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
-- rating, and what about it doesn't suit someone, without saying who. SkywayHero's top
-- three are marked. In a plan that takes votes, who voted for it and Vote; for the
-- organizer of a plan they pick themselves, Pick. A place someone voted for that's too
-- far for someone (no max_seconds) says so.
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
    rank int,
    missing_diets text[],
    over_budget int,
    other_cuisine int,
    voters text[],
    mine boolean,
    can_vote boolean,
    can_pick boolean
)
returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<li class="hstack justify-between{{top_class}}">
    <span class="vstack gap-1">
        <span class="hstack gap-2"><a href="/places/{{slug}}"><strong>{{name}}</strong></a>{{{top}}}</span>
        <small class="text-light">{{{details}}}</small>
        <small class="hstack gap-2">{{{walk}}} · {{{stars}}}</small>{{{misfits}}}
    </span>
    <span class="hstack gap-2">{{{votes}}}{{{pick_button}}}</span>
</li>$html$,

        vals => jsonb_build_object(
            'top_class', case when rank <= 3 then ' top-pick' else '' end,
            'slug', slug,
            'name', name,
            'top', case when rank <= 3 then internal.badge('#' || rank || ' pick') else '' end,
            'details', internal.place_details(category, price, building),
            'walk',
                case when max_seconds is null
                    then '<span class="text-light">Too far for someone</span>'
                    else internal.badge(internal.fmt_walk(max_seconds) || ' longest walk', 'secondary')
                end,
            'stars', internal.stars(avg_rating),
            'misfits',
                case when m.text <> ''
                    then internal.tpl(
                        template => '<small class="misfit">{{{icon}}} {{text}}</small>',
                        vals => jsonb_build_object('icon', internal.icon('alert'), 'text', m.text)
                    )
                    else ''
                end,
            'votes',
                case when can_vote
                    then internal.tpl(
                        template => '<small class="text-light"><strong>{{votes}}</strong> {{votes_word}}</small>{{{voters}}}{{{vote_button}}}',
                        vals => jsonb_build_object(
                            'votes', coalesce(cardinality(voters), 0),
                            'votes_word', internal.plural(coalesce(cardinality(voters), 0), 'vote', 'votes'),
                            'voters',
                                case when voters is not null
                                    then internal.avatars(voters, 'Votes from ' || internal.and_list(voters))
                                    else ''
                                end,
                            'vote_button', internal.vote_button(plan_code, business_id, mine)
                        )
                    )
                    else ''
                end,
            'pick_button', case when can_pick then internal.pick_button(plan_code, business_id, name) else '' end
        )
    )
    from (
        select concat_ws(
            ' · ',
            case when cardinality(missing_diets) > 0
                then 'No ' || internal.or_list(internal.diet_words(missing_diets)) || ' option listed'
            end,
            case when over_budget > 0
                then 'Over budget for ' || over_budget || ' ' || internal.plural(over_budget, 'person', 'people')
            end,
            case when other_cuisine > 0
                then 'Not what ' || other_cuisine || ' ' || internal.plural(other_cuisine, 'person is', 'people are')
                    || ' in the mood for'
            end
        ) as text
    ) m
$$;

-- An open plan's Where to? card: how the plan picks, the dietary needs the group has
-- (never whose), a warning when no place suits everyone, the place deciding now would
-- pick (with Decide now for the organizer), and the suggestions (list items); or why there
-- are none. When the plan takes votes, the most votes wins and a tie goes to the place
-- higher on the list; when SkywayHero picks, it's the top one.
create or replace function internal.where_to_card(
    plan_code text,
    choose_by text,
    max_walk int,
    items_html text,
    n_started int,
    suits_everyone boolean,
    needs text[],
    leader_id bigint,
    leader text,
    can_decide boolean
)
returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case
                when items_html is not null
                    then $html$
<section class="card">
    <h2>Where to? <small class="text-light">within {{max_walk}} min of everyone</small></h2>
    <p class="text-light"><small>{{how}}</small></p>{{{needs}}}{{{nobody_suits}}}{{{decide}}}
    <ul class="unstyled rows">{{{items}}}</ul>
</section>$html$
                when n_started = 0
                    then '<section class="card"><h2>Where to?</h2><p class="text-light">Set where you''re starting from, and suggestions appear here.</p></section>'
                else '<section class="card"><h2>Where to?</h2><p class="text-light">Nothing is within {{max_walk}} minutes of everyone. '
                    'To allow a longer walk, edit the details at the top.</p></section>'
            end,

        vals => jsonb_build_object(
            'max_walk', max_walk,
            'items', items_html,
            'how',
                'Best first: places that suit everyone''s dietary needs, tastes and budgets, then the fairest walk. '
                    || case choose_by
                        when 'votes' then 'Vote for the ones you''d like. When the organizer decides, the most votes wins.'
                        when 'skywayhero' then 'When the organizer decides, SkywayHero goes with the top one.'
                        else 'The organizer picks.'
                    end,
            'needs',
                case when cardinality(needs) > 0
                    then internal.tpl(
                        template => '<p class="text-light"><small>The group needs {{needs}} options. Each place lists its own, so they''re not a guarantee.</small></p>',
                        vals => jsonb_build_object('needs', internal.and_list(internal.diet_words(needs)))
                    )
                    else ''
                end,
            'nobody_suits',
                case when not suits_everyone
                    then internal.tpl(
                        template => '<div role="alert" data-variant="warning" class="mb-4"><p>Nothing within {{max_walk}} min suits everyone, so the places that suit the most people come first.</p></div>',
                        vals => jsonb_build_object('max_walk', max_walk)
                    )
                    else ''
                end,
            'decide',
                case when choose_by in ('votes', 'skywayhero') and leader is not null
                    then internal.tpl(
                        template => '<p class="hstack justify-between decide"><span>If decided now: <strong>{{leader}}</strong></span>{{{button}}}</p>',
                        vals => jsonb_build_object(
                            'leader', leader,
                            'button',
                                case when can_decide
                                    then internal.tpl(
                                        template => $html$<button class="small" hx-post="/rpc/lunch_decide" hx-target="#plan" hx-vals='{{{vals}}}' hx-confirm="Go to {{leader}}? Everyone gets an email.">Decide now</button>$html$,
                                        vals => jsonb_build_object(
                                            'vals', internal.hx_vals(jsonb_build_object('code', plan_code, 'business_id', leader_id)),
                                            'leader', leader
                                        )
                                    )
                                    else ''
                                end
                        )
                    )
                    else ''
                end
        )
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

-- A decided plan's card: where we're going, everyone's walk there (list items), and for
-- the organizer, a button to choose again (Reopen voting, when the plan takes votes).
create or replace function internal.decision_card(
    plan_code text,
    choose_by text,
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
                        template => $html$<button class="outline small" hx-post="/rpc/lunch_reopen" hx-target="#plan" hx-vals='{{{vals}}}'>{{label}}</button>$html$,
                        vals => jsonb_build_object(
                            'vals', internal.hx_vals(jsonb_build_object('code', plan_code)),
                            'label', case when choose_by = 'votes' then 'Reopen voting' else 'Choose again' end
                        )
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
                        template => '<p class="text-light"><small>{{names}} {{verb}} set a starting building yet, so suggestions don''t count their walk.</small></p>',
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
