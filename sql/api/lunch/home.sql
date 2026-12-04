-- GET /lunch  Your lunch plans, and the form to start one.

create or replace function api.lunch_home() returns api."text/html"
language plpgsql stable as $$
declare
    upcoming text;
    past     text;
begin
    if internal.uid() is null then
        return internal.page('Lunch', internal.login_prompt('plan lunch with coworkers', '/lunch'));
    end if;

    -- Row-level security: only plans you take part in are visible.
    select string_agg(internal.plan_row(p), '' order by p.lunch_at)
    into upcoming
    from data.lunch_plans p
    where p.lunch_at >= now() - interval '3 hours' and p.status <> 'cancelled';
    select string_agg(internal.plan_row(p), '' order by p.lunch_at desc)
    into past
    from (
        select *
        from data.lunch_plans p
        where p.lunch_at < now() - interval '3 hours' or p.status = 'cancelled'
        order by p.lunch_at desc
        limit 10
    ) p;

    return internal.page(
        title => 'Lunch',
        body => internal.tpl(
            template => $html$
<header class="mb-6">
    <h1>Group lunch</h1>
    <p class="text-light">Start a plan, send the link to coworkers, and SkywayHero suggests places that are a fair walk for everyone. Vote, pick, go.</p>
</header>
<div class="row">
    <form class="card col-6" hx-post="/rpc/lunch_create" autocomplete="off">
        <h2>Start a lunch</h2>
        <input type="hidden" name="request_key" value="{{request_key}}">
        <label data-field>What's the occasion? <input name="title" value="Lunch" required maxlength="80"></label>
        <div class="row">
            <label data-field class="col-4">Day <input type="date" name="day" value="{{today}}" required></label>
            <label data-field class="col-4">Time <input type="time" name="lunch_time" value="11:45" step="300" required></label>
            <label data-field class="col-4">Walk at most <select name="max_walk">{{{walk_options}}}</select></label>
        </div>
        <button type="submit">Start planning</button>
    </form>
    <section class="card col-6">
        <h2>Coming up</h2>
        {{{upcoming}}}
        {{{past}}}
    </section>
</div>$html$,

            vals => jsonb_build_object(
                'request_key', gen_random_uuid(),
                'today', to_char(now() at time zone 'America/Chicago', 'YYYY-MM-DD'),
                'walk_options', internal.walk_options(10),
                'upcoming', coalesce(
                    '<ul class="unstyled rows">' || upcoming || '</ul>',
                    '<p class="text-light">Nothing planned yet.</p>'
                ),
                'past', coalesce('<h3>Earlier</h3><ul class="unstyled rows">' || past || '</ul>', '')
            )
        )
    );
end $$;
