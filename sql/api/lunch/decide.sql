-- POST /rpc/lunch_decide  The organizer picks the place; everyone gets an email.

create or replace function api.lunch_decide(code text, business_id bigint) returns api."text/html"
language plpgsql security definer set search_path = '' as $$
declare
    p      data.lunch_plans := internal.my_plan(lunch_decide.code);
    err    text := internal.lunch_guard(p, true, true);
    place  text;
    origin text := coalesce(private.secret('app_origin'), '');
begin
    if err is not null then
        return internal.reject(err);
    end if;
    select b.name into place from data.live_businesses b where b.id = lunch_decide.business_id;
    if place is null then
        return internal.reject('That place is no longer listed.');
    end if;

    perform internal.emit('lunch:' || p.id, 'PlanDecided', jsonb_build_object('business_id', lunch_decide.business_id));

    -- Tell everyone else, at their primary address. The outbox rows commit (or roll
    -- back) with the decision.
    perform internal.queue_mail(
        to_email => e.email,
        subject => 'Lunch is at ' || place,
        html => internal.email_html(
            heading => p.title || ': ' || place,
            body_html => internal.tpl(
                template => '<p>{{when}}, {{place}}.</p>',
                vals => jsonb_build_object('when', internal.fmt_when(p.lunch_at), 'place', place)
            ),
            button_label => 'See your route',
            button_url => origin || '/lunch/' || p.code
        )
    )
    from data.lunch_participants lp
        join data.user_emails e on e.user_id = lp.user_id and e.is_primary
    where lp.plan_id = p.id and lp.user_id <> internal.uid();

    -- With synchronous replicas configured, wait until they have applied this, so a
    -- refetch on any replica sees the decision. A no-op without replicas.
    perform set_config('synchronous_commit', 'remote_apply', true);
    return api.lunch_body(lunch_decide.code);
end $$;
