-- GET /support  Ways to help SkywayHero: rate places, bring your team, report
-- problems, chip in.

create or replace function api.support() returns api."text/html"
language sql stable as $$
    select internal.page(
        title => 'Support',
        body => $html$
<div class="row"><div class="col-8 offset-2">
    <header class="mb-6">
        <h1>Support SkywayHero</h1>
        <p>Hello! My name is <a href="https://ian.wold.guru/">Ian Wold</a>, I'm a software engineer in Minneapolis, and I created and maintain SkywayHero. It's free and open source, and it's going to stay that way, with no ads and no tracking.</p>
        <p class="text-light">If it's saved you a cold walk, here's how you can help.</p>
    </header>

    <div class="row ways mb-4">
        <section class="card col-6">
            <h2>Rate the places you go</h2>
            <p>Your stars, and a line about what you had, help coworkers and visitors choose.</p>
            <p class="hstack"><a class="button outline small" href="/places?category=restaurants">Find a place</a> <a class="button outline small" href="/reviews">My reviews</a></p>
        </section>
        <section class="card col-6">
            <h2>Bring your team</h2>
            <p>Plan your next lunch here and send the link. Suggestions are a fair walk for everyone who joins, and everyone gets a route there.</p>
            <p><a class="button outline small" href="/lunch">Start a lunch</a></p>
        </section>
        <section class="card col-6">
            <h2>Tell me what's wrong</h2>
            <p>A skyway that's closed, hours that changed, a place that's gone or one that's missing: open an issue on GitHub, and I'll fix the map.</p>
            <p><a class="button outline small" href="https://github.com/IanWold/SkywayHero/issues/new">Report a problem</a></p>
        </section>
        <section class="card col-6">
            <h2>Chip in</h2>
            <p>SkywayHero is built to keep server costs low, but they still add up. If you or your team find it useful, please consider buying me a coffee. I promise to spend it on servers, not coffee.</p>
            <p><a class="button small" href="https://ko-fi.com/ianwold">Buy me a coffee</a></p>
        </section>
    </div>
    <p class="text-light"><small>SkywayHero is open source, and fixes are welcome: <a href="https://github.com/IanWold/SkywayHero">see the code on GitHub</a>.</small></p>
</div></div>
$html$
    )
$$;
