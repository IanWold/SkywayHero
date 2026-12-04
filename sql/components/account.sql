-- The account page's pieces: the form, and your email addresses.

create or replace function internal.account_form() returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<form hx-post="/rpc/account_save" hx-target="this" hx-swap="outerHTML" class="card" autocomplete="off">
    <label data-field>Username <input name="username" value="{{username}}" required maxlength="30" pattern="[A-Za-z0-9._\-]{2,30}">
        <small data-hint>What others see. Letters, numbers, dots, dashes and underscores.</small></label>
    <label data-field>Your building <select name="home">{{{buildings}}}</select>
        <small data-hint>Walking times and lunch suggestions start here.</small></label>
    <button type="submit">Save</button>
</form>$html$,

        vals => jsonb_build_object(
            'username', u.username,
            'buildings', internal.building_options(u.home_building_id, 'Not set')
        )
    )
    from data.users u
    where u.id = internal.uid()
$$;

-- One of your addresses: the primary one says so, any other can become primary or go.
create or replace function internal.account_email_row(email text, is_primary boolean) returns text
language sql stable as $$
    select internal.tpl(
        template =>
            case when is_primary
                then $html$
<li class="hstack justify-between">
    <span>{{email}}</span>
    {{{primary}}}
</li>$html$
                else $html$
<li class="hstack justify-between">
    <span>{{email}}</span>
    <span class="hstack gap-2">
        <button class="outline small" hx-post="/rpc/account_email_primary" hx-target="#emails" hx-swap="outerHTML" hx-vals='{{{vals}}}'>Make primary</button>
        <button class="ghost small" hx-post="/rpc/account_email_remove" hx-target="#emails" hx-swap="outerHTML" hx-vals='{{{vals}}}' hx-confirm="Remove {{email}}?">Remove</button>
    </span>
</li>$html$
            end,

        vals => jsonb_build_object(
            'email', email,
            'primary', internal.badge('Primary', 'success'),
            'vals', internal.hx_vals(jsonb_build_object('email', email))
        )
    )
$$;

-- Your email addresses, and the form to add one.
create or replace function internal.account_emails() returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<section id="emails" class="card mt-4">
    <h2>Your emails</h2>
    <p class="text-light"><small>Sign in with any of them. Email from SkywayHero goes to your primary one.</small></p>
    <ul class="unstyled rows">{{{rows}}}</ul>
    <form class="mt-4" hx-post="/rpc/account_email_add" hx-target="#emails" hx-swap="outerHTML" autocomplete="off">
        <fieldset class="group">
            <input type="email" name="email" placeholder="you@work.example.com" required aria-label="Email to add">
            <button type="submit">Add</button>
        </fieldset>
    </form>
</section>$html$,

        vals => jsonb_build_object(
            'rows', string_agg(
                internal.account_email_row(e.email, e.is_primary),
                ''
                order by e.is_primary desc, e.added_at, e.email
            )
        )
    )
    from data.user_emails e
    where e.user_id = internal.uid()
$$;
