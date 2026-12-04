-- GET /admin  For admins: links to the admin pages.

create or replace function api.admin() returns api."text/html"
language plpgsql stable as $$
declare
    waiting int;
begin
    if not internal.is_admin() then
        return internal.admins_only('see the admin pages');
    end if;
    select count(*)::int into waiting from data.suggestions s where s.status = 'open';

    return internal.page(
        title => 'Admin',
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-6 offset-3">
    <h1>Admin</h1>
    <ul class="unstyled rows">
        <li><a href="/admin/suggestions"><strong>Suggested edits</strong></a> {{{waiting}}}<p class="mt-1">Problems people have reported with places, buildings, skyways and reviews.</p></li>
        <li><a href="/admin/places/new"><strong>Add a place</strong></a><p class="mt-1">Add a restaurant, cafe, shop or service to a building.</p></li>
        <li><a href="/admin/stats"><strong>Stats</strong></a><p class="mt-1">How much SkywayHero is used, and how busy and fast each endpoint is.</p></li>
    </ul>
    <p class="text-light mt-4">To edit a place or mark it closed, open its page and choose Edit.</p>
</div></div>
$html$,

            vals => jsonb_build_object(
                'waiting', case when waiting > 0 then internal.badge(waiting || ' waiting', 'warning') else '' end
            )
        )
    );
end $$;
