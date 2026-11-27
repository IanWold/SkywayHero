-- GET /login  Sign-in form.

create or replace function api.login_page(next text default '/') returns api."text/html"
language sql stable as $$
  select internal.page('Sign in', format($html$
<section class="card narrow">
  <h1>Sign in</h1>
  <form hx-post="/rpc/login" hx-target="#auth-msg" class="stack">
    <input type="hidden" name="next" value="%1$s">
    <label>Email <input type="email" name="email" required autocomplete="email" autofocus></label>
    <label>Password <input type="password" name="password" required autocomplete="current-password"></label>
    <div id="auth-msg" role="alert"></div>
    <button type="submit">Sign in</button>
  </form>
  <p class="muted">New here? <a href="/signup?next=%2$s">Create an account</a></p>
</section>$html$, internal.h(internal.safe_next(next)), internal.urlencode(internal.safe_next(next))))
$$;
