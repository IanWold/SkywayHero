-- GET /help  How to get around, common questions, and what SkywayHero is.

create or replace function api.help() returns api."text/html"
language sql stable as $$
    select internal.page(
        title => 'Help + About',
        body => $html$
<div class="row"><div class="col-8 offset-2">
    <header class="mb-6">
        <h1>Help + About</h1>
        <p class="text-light">How to get around SkywayHero, answers to common questions, and what it is.</p>
    </header>

    <section class="mb-8">
        <h2>Getting around</h2>
        <ul class="unstyled rows">
            <li><strong>The map</strong><p class="mt-1">Drag the map to move it, and scroll or pinch to zoom; the + and − buttons at the bottom right zoom too. Your building is the star. Click or tap a building to see its skyway hours, the skyways it connects to and the places inside.</p></li>
            <li><strong>Search and Discover</strong><p class="mt-1">Search for a dish, a kind of store or a building. Click into the empty search box to browse restaurants, cafes, landmarks, shops, services and hotels.</p></li>
            <li><strong>Routes</strong><p class="mt-1">Use Find route on any building, place or search result, or the arrow beside the search box. When you're signed in, routes start from your building. A route goes through buildings that are open now when it can, and marks any building on the way that's closed. It never uses a skyway that's closed for repairs.</p></li>
            <li><strong>Group lunch</strong><p class="mt-1">Start a plan and send the link to your coworkers. SkywayHero suggests places that are a fair walk for everyone and suit everyone's dietary needs, what they're in the mood for and their budget. Pick the place yourself, let everyone vote, or let SkywayHero pick.</p></li>
            <li><strong>Your account</strong><p class="mt-1">Set your building and any dietary needs in <a href="/account">My account</a>, so walking times and lunch suggestions start from there. Others in a lunch see what the group needs, never whose needs they are.</p></li>
        </ul>
    </section>

    <section class="mb-8">
        <h2>Questions</h2>
        <details><summary>Is the skyway always open?</summary><p>No. Each building opens its part of the skyway on its own hours, usually longest on weekdays and shorter or not at all at weekends. A building's page lists its hours, and routes go around buildings that are closed now when they can.</p></details>
        <details><summary>Do I need an account?</summary><p>Not to look around, search or find a route. You need one to rate places, plan a lunch with coworkers, and have routes and walking times start from your building.</p></details>
        <details><summary>Why can't I find a place I know?</summary><p>The map and the places in this version are samples while the real ones are added. If something is missing, <a href="/support">let me know</a>.</p></details>
        <details><summary>Something's wrong. How do I tell you?</summary><p>Use Suggest an edit on a place or a building, or the flag beside a skyway or a review, and an admin will put it right. You need to be signed in.</p></details>
    </section>

    <section>
        <h2>About SkywayHero</h2>
        <p>SkywayHero is a guide to the Minneapolis skyway, the enclosed walkways that link downtown buildings above the street: the buildings, the places in them and the walks between them. It's made for planning lunch with coworkers without going outside, and for finding your way when you're new downtown.</p>
        <p>To see what's working, SkywayHero counts how often its pages are used and how many lunches get planned. There are no ads, trackers or third-party analytics.</p>
        <p class="text-light"><small>Made and maintained by <a href="https://ian.wold.guru/">Ian Wold</a>; the code is <a href="https://github.com/IanWold/SkywayHero">on GitHub</a>. Map and business data in this build are samples, not surveyed. Built with PostgreSQL, PostgREST and htmx, styled with <a href="https://oat.ink">Oat</a> (MIT licence, by Kailash Nadh), and the map moves with <a href="https://github.com/timmywil/panzoom">Panzoom</a> (MIT licence, by Timmy Willison).</small></p>
        <p class="mt-4"><a class="button outline" href="/support">Support SkywayHero</a></p>
    </section>
</div></div>
$html$
    )
$$;
