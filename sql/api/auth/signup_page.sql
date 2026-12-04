-- GET /signup  Account form.

create or replace function api.signup_page(next text default '/') returns api."text/html"
language sql stable as $$
    select internal.page(
        title => 'Create an account',
        body => internal.tpl(
            template => $html$
<div class="row"><section class="card col-6 offset-3">
    <h1>Create an account</h1>
    <p class="text-light">Rate places, plan routes from your desk, and organize lunch with coworkers.</p>
    <form hx-post="/rpc/signup" hx-target="#auth-msg">
        <input type="hidden" name="next" value="{{next}}">
        <label data-field>Username <input name="username" required maxlength="30" pattern="[A-Za-z0-9._\-]{2,30}" autocomplete="username"></label>
        <label data-field>Email <input type="email" name="email" required autocomplete="email"></label>
        <label data-field>Password <input type="password" name="password" required minlength="8" autocomplete="new-password">
            <small data-hint>At least 8 characters</small></label>
        <label data-field>Where do you work? <select name="home">{{{buildings}}}</select>
            <small data-hint>Used to show walking times. You can change it later.</small></label>
        <div id="auth-msg"></div>
        <button type="submit">Create account</button>
    </form>
    <p class="text-light mt-4">Already have an account? <a href="/login?next={{next_param}}">Sign in</a></p>
</section></div>$html$,

            vals => jsonb_build_object(
                'next', internal.safe_next(next),
                'buildings', internal.building_options(null, 'Pick your building (optional)'),
                'next_param', internal.urlencode(internal.safe_next(next))
            )
        )
    )
$$;
