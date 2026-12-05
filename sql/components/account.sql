-- Your own pages (your lunches, your reviews and your account) and the account page's
-- pieces: the form, and your email addresses.

-- One of your own pages: a narrow column under tabs that go between them. path is the
-- page's own address, which gets the selected tab.
create or replace function internal.account_page(title text, path text, body_html text) returns text
language sql stable as $$
    select internal.page(
        title => title,
        body => internal.tpl(
            template => $html$
<div class="row"><div class="col-6 offset-3">
    <nav class="tabs" aria-label="Your lunches, reviews and account">{{{tabs}}}</nav>
    {{{body}}}
</div></div>$html$,

            vals => jsonb_build_object(
                'tabs', (
                    select string_agg(
                        internal.tpl(
                            template =>
                                case when t.href = account_page.path
                                    then '<a href="{{href}}" aria-current="page">{{label}}</a>'
                                    else '<a href="{{href}}">{{label}}</a>'
                                end,
                            vals => jsonb_build_object('href', t.href, 'label', t.label)
                        ),
                        ''
                        order by t.ord
                    )
                    from (values
                        (1, '/lunch', 'Lunches'),
                        (2, '/reviews', 'Reviews'),
                        (3, '/account', 'Account')
                    ) t(ord, href, label)
                ),
                'body', body_html
            )
        )
    )
$$;

create or replace function internal.account_form() returns text
language sql stable as $$
    select internal.tpl(
        template => $html$
<form hx-post="/rpc/account_save" hx-target="this" hx-swap="outerHTML" class="card" autocomplete="off">
    <label data-field>Username <input name="username" value="{{username}}" required maxlength="30" pattern="[A-Za-z0-9._\-]{2,30}">
        <small data-hint>What others see. Letters, numbers, dots, dashes and underscores.</small></label>
    <label data-field>Your building <select name="home">{{{buildings}}}</select>
        <small data-hint>Walking times and lunch suggestions start here.</small></label>
    {{{diets}}}
    <button type="submit">Save</button>
</form>$html$,

        vals => jsonb_build_object(
            'username', u.username,
            'buildings', internal.building_options(u.home_building_id, 'Not set'),
            'diets', internal.diet_fieldset(
                legend => 'Dietary needs',
                hint => 'Lunch suggestions look for places that list these. The others in a lunch see what the group needs, never whose needs they are.',
                selected => internal.my_diets()
            )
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
