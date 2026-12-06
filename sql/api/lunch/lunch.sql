-- GET /lunch/<code>  A lunch plan (an invite card if you haven't joined).

create or replace function api.lunch(code text) returns api."text/html"
language plpgsql stable as $$
declare
    p data.lunch_plans;
    t record;
begin
    if internal.uid() is null then
        return internal.page('Lunch', internal.login_prompt('join this lunch', '/lunch/' || code));
    end if;

    p := internal.my_plan(code);

    if p.id is null then
        select * into t from internal.plan_teaser(code);
        
        if not found then
            return internal.not_found('lunch plan');
        end if;

        return internal.page(
            title => t.title,
            body => internal.tpl(
                template => $html$
<div class="row"><section class="card col-6 offset-3 align-center">
    <p class="hstack justify-center gap-2 mb-2"><small class="text-light">{{organizer}} invited you to lunch</small></p>
    <h1 class="mt-2">{{title}}</h1>
    <p class="text-light">{{when}}{{place}} · {{people}} {{people_word}} so far</p>
    {{{join}}}
</section></div>$html$,

                vals => jsonb_build_object(
                    'organizer', t.organizer,
                    'title', t.title,
                    'when', internal.fmt_when(t.lunch_at),
                    'place', coalesce(' at ' || t.place, ''),
                    'people', t.people,
                    'people_word', internal.plural(t.people, 'person', 'people'),
                    'join',
                        case when t.status = 'cancelled'
                            then '<p class="text-light">This lunch was cancelled.</p>'
                            else internal.tpl(
                                template => $t$<button hx-post="/rpc/lunch_join" hx-vals='{{{vals}}}'>Join this lunch</button>$t$,
                                vals => jsonb_build_object('vals', internal.hx_vals(jsonb_build_object('code', code)))
                            )
                        end
                )
            )
        );
    end if;

    -- Subscribe to this plan's topic; on "changed", refetch the body from the primary.
    -- static/app.js drops the refetch while you're editing the details in the header or
    -- typing in the invite box, which it would wipe: Save, Cancel and Invite bring the
    -- plan up to date afterwards. The swap settles at once (settle:0ms, which the plan's
    -- forms inherit): during htmx's default 20 ms settle the new controls aren't wired up
    -- yet, so a choice made just after an update would show but never be saved.
    return internal.page(
        title => p.title,
        body => internal.tpl(
            template => $html$
<div class="lunch" hx-ext="sse" sse-connect="/.well-known/mercure?match=lunch/{{id}}">
    <div id="plan" hx-get="/rpc/lunch_body?code={{code}}" hx-trigger="sse:changed" hx-swap="innerHTML settle:0ms">{{{body}}}</div>
</div>$html$,

            vals => jsonb_build_object('id', p.id, 'code', p.code, 'body', api.lunch_body(code))
        )
    );
end $$;
