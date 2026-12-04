-- GET /login  Sign-in form.

create or replace function api.login_page(next text default '/') returns api."text/html"
language sql stable as $$
    select internal.page(
        title => 'Sign in',
        body => internal.tpl(
            template => $html$
<div class="row"><section class="card col-6 offset-3">
    <h1>Sign in</h1>
    <form hx-post="/rpc/login" hx-target="#auth-msg">
        <input type="hidden" name="next" value="{{next}}">
        <label data-field>Username or email <input name="username_or_email" required autocomplete="username" autocapitalize="none" autofocus></label>
        <label data-field>Password <input type="password" name="password" required autocomplete="current-password"></label>
        <div id="auth-msg"></div>
        <button type="submit">Sign in</button>
    </form>
    <p class="text-light mt-4">New here? <a href="/signup?next={{next_param}}">Create an account</a></p>
</section></div>$html$,

            vals => jsonb_build_object(
                'next', internal.safe_next(next),
                'next_param', internal.urlencode(internal.safe_next(next))
            )
        )
    )
$$;
