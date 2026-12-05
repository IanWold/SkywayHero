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

    select string_agg(internal.plan_row(p), '' order by p.lunch_at) into upcoming
        from data.lunch_plans p
        where p.lunch_at >= now() - interval '3 hours' and p.status <> 'cancelled';

    select string_agg(internal.plan_row(p), '' order by p.lunch_at desc) into past
        from (
            select *
            from data.lunch_plans p
            where p.lunch_at < now() - interval '3 hours' or p.status = 'cancelled'
            order by p.lunch_at desc
            limit 10
        ) p;

    return internal.account_page(
        title => 'Lunch',
        path => '/lunch',
        body_html => internal.tpl(
            template => $html$
<form class="card" hx-post="/rpc/lunch_create" autocomplete="off">
    <h2>Start a lunch</h2>
    <input type="hidden" name="request_key" value="{{request_key}}">
    <label data-field>What's the occasion? <input name="title" value="Lunch" required maxlength="80"></label>
    <div class="row">
        <label data-field class="col-4">Day <input type="date" name="day" value="{{today}}" required></label>
        <label data-field class="col-4">Time <input type="time" name="lunch_time" value="11:45" step="300" required></label>
        <label data-field class="col-4">Walk at most <select name="max_walk">{{{walk_options}}}</select></label>
    </div>
    <fieldset>
        <legend>Who picks the place?</legend>
        <div class="vstack gap-2">
            <label><input type="radio" name="choose_by" value="votes" checked> Most votes wins</label>
            <label><input type="radio" name="choose_by" value="skywayhero"> SkywayHero automatically chooses</label>
            <label><input type="radio" name="choose_by" value="organizer"> I'll pick</label>
        </div>
    </fieldset>
    <label data-field class="pick-place">Place <select name="business_id">{{{places}}}</select></label>
    <button type="submit">Start planning</button>
</form>
<section class="card mt-4">
    <h2>Coming up</h2>
    {{{upcoming}}}
    {{{past}}}
</section>$html$,

            vals => jsonb_build_object(
                'request_key', gen_random_uuid(),
                'today', to_char(now() at time zone 'America/Chicago', 'YYYY-MM-DD'),
                'walk_options', internal.walk_options(10),
                'places', internal.lunch_place_options(),
                'upcoming', coalesce(
                    '<ul class="unstyled rows">' || upcoming || '</ul>',
                    '<p class="text-light">Nothing planned yet.</p>'
                ),
                'past', coalesce('<h3>Earlier</h3><ul class="unstyled rows">' || past || '</ul>', '')
            )
        )
    );
end $$;
