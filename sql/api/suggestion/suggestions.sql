-- GET /admin/suggestions  For admins: the suggested edits waiting, oldest first.

create or replace function api.suggestions() returns api."text/html"
language plpgsql stable as $$
begin
    if not internal.is_admin() then
        return internal.admins_only('see suggested edits');
    end if;

    return internal.page(
        title => 'Suggested edits',
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-8 offset-2">
    <header class="mb-6">
        <h1>Suggested edits</h1>
        <p class="text-light">What people have reported, oldest first. Apply the change, or make it by hand and mark it done; reject what isn't right.</p>
    </header>
    <section id="suggestions">{{{queue}}}</section>
</div></div>$html$,

            vals => jsonb_build_object('queue', internal.suggestion_queue())
        )
    );
end $$;
