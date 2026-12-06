-- Privileges for the web roles: tables first, then functions. Re-runnable
-- (scripts/apply runs it after loading any file), so new functions get the right
-- grants. Not granted to web roles at all: data.outbox, data.audit_log,
-- data.request_keys, data.skyway_nodes, private.*, net.*, cron.*

grant usage on schema api, internal, data to web_anon, web_user;

grant select on
    data.buildings,
    data.building_hours,
    data.junctions,
    data.skyway_links,
    data.walk_edges,
    data.skyway_spots,
    data.streets,
    data.categories,
    data.businesses,
    data.live_businesses,
    data.business_ratings
to web_anon, web_user;

-- Admins add and edit places (pages: /admin/places/...).
grant
    insert (slug, building_id, category_id, name, level, suite, description, tags, price, phone, website, hours_note, diets),
    update (
        slug,
        building_id,
        category_id,
        name,
        level,
        suite,
        description,
        tags,
        price,
        phone,
        website,
        hours_note,
        diets,
        version,
        deleted_at
    )
on data.businesses to web_user;

-- Not diets: someone's dietary needs are private. internal.my_diets() reads your own, and
-- internal.lunch_suggestions only says which needs a place doesn't list, not whose they are.
grant select (id, username, home_building_id) on data.users to web_anon, web_user;

grant update (username, home_building_id, diets) on data.users to web_user;

-- Your own email addresses (row-level security), on the account page.
grant select, insert (email, user_id), update (is_primary), delete on data.user_emails to web_user;

grant select on data.reviews, data.live_reviews to web_anon, web_user;

-- deleted_at: admins remove a reported review (sql/api/suggestion/apply.sql).
grant
    insert (business_id, user_id, rating, body),
    update (rating, body, updated_at, deleted_at)
on data.reviews to web_user;

-- Suggested edits: you send them; admins read them, close and reopen skyways, and
-- resolve them (sql/api/suggestion/).
grant
    select,
    insert (user_id, business_id, building_id, to_building_id, review_id, problem, closed_until, note),
    update (status, resolved_by, resolved_at)
on data.suggestions to web_user;

grant update (closed_until) on data.skyway_links to web_user;

grant select on
    data.lunch_plans,
    data.lunch_participants,
    data.lunch_votes,
    data.lunch_invites,
    data.events
to web_user;

grant execute on all functions in schema api to web_user;

-- Endpoints anyone can call, signed in or not. Every other endpoint is members only,
-- including new ones until they're listed here: an anonymous call gets 401, which
-- Caddy turns into a redirect to /login. Pages that only make sense signed in, like
-- /account, are listed so they can ask you to sign in (internal.login_prompt).
revoke execute on all functions in schema api from web_anon;

do $$
declare
    f regprocedure;
begin
    for f in
        select p.oid::regprocedure
        from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'api'
            and p.proname = any (array[
                'home',
                'places',
                'place',
                'place_results',
                'building',
                'route',
                'health',
                'help',
                'support',
                'login_page',
                'login',
                'signup_page',
                'signup',
                'logout',
                'account',
                'reviews',
                'lunch_home',
                'lunch',
                'suggestion_new'
            ])
    loop
        execute format('grant execute on function %s to web_anon', f);
    end loop;
end $$;

grant execute on all functions in schema internal to web_anon, web_user;

-- Internal functions that only run inside security definer code, triggers or jobs.
do $$
declare
    f regprocedure;
begin
    for f in
        select p.oid::regprocedure
        from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'internal'
            and p.proname = any (array[
                'jwt_sign',
                'start_session',
                'random_code',
                'mercure_url',
                'mercure_token',
                'publish',
                'emit',
                'apply_lunch_event',
                'rebuild_lunch_projections',
                'queue_mail',
                'mail_request',
                'send_pending',
                'save_endpoint_stats'
            ])
    loop
        execute format('revoke execute on function %s from web_anon, web_user', f);
    end loop;
end $$;

notify pgrst, 'reload schema';
