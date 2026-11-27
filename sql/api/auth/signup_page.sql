-- GET /signup  Account form.

create or replace function api.signup_page(next text default '/') returns api."text/html"
language sql stable as $$
  select internal.page('Create an account', format($html$
<section class="card narrow">
  <h1>Create an account</h1>
  <p class="muted">Rate places, plan routes from your desk, and organize lunch with coworkers.</p>
  <form hx-post="/rpc/signup" hx-target="#auth-msg" class="stack">
    <input type="hidden" name="next" value="%1$s">
    <label>Your name <input name="display_name" required maxlength="60" autocomplete="name"></label>
    <label>Email <input type="email" name="email" required autocomplete="email"></label>
    <label>Password <input type="password" name="password" required minlength="8" autocomplete="new-password">
      <span class="muted small">At least 8 characters</span></label>
    <label>Where do you work? <select name="home">%2$s</select>
      <span class="muted small">Used to show walking times. You can change it later.</span></label>
    <div id="auth-msg" role="alert"></div>
    <button type="submit">Create account</button>
  </form>
  <p class="muted">Already have an account? <a href="/login?next=%3$s">Sign in</a></p>
</section>$html$,
    internal.h(internal.safe_next(next)),
    internal.building_options(null, 'Pick your building (optional)'),
    internal.urlencode(internal.safe_next(next))))
$$;
