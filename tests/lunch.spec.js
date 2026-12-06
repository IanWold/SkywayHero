// The lunch planner, with two or three people in their own browsers: starting a plan,
// joining from its link, the three ways to pick a place (everyone votes, SkywayHero picks,
// the organizer picks), dietary needs, cuisine and budget, inviting people, leaving and
// cancelling. Everyone else's page follows along by itself (live updates over SSE), but
// never wipes what someone is typing in the plan.
import { test, expect, unique, nextWeekday, startLunch, subscribed } from './fixtures.js';

// The places the plan suggests (each has a Vote button), the Where to? card and its places,
// and the Who's coming card.
const suggestions = page => page.locator('#plan li').filter({ has: page.getByRole('button', { name: /^Vote/ }) });
const whereTo = page => page.locator('#plan section').filter({ has: page.getByRole('heading', { name: /^Where to\?/ }) });
const places = page => whereTo(page).getByRole('listitem');
const place = (page, name) => places(page).filter({ has: page.getByRole('link', { name, exact: true }) });
const whosComing = page => page.locator('#plan section').filter({ has: page.getByRole('heading', { name: /^Who's coming/ }) });

// Tick dietary needs on your account.
async function setNeeds(page, ...needs) {
    await page.goto('/account');
    for (const need of needs) await page.getByLabel(need).check();
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByText('Saved.')).toBeVisible();
}

// Press Join this lunch on a plan's invite card, and wait until the plan's page that follows is
// subscribed to live updates: one sent before then wouldn't reach it.
async function join(page) {
    const live = subscribed(page);
    await page.getByRole('button', { name: 'Join this lunch' }).click();
    await live;
}

// Waits for a live update to refetch the plan on this page, then a moment for htmx to swap
// it in, or not. Call it before the change that sends the update.
async function liveUpdate(page) {
    const refetch = await page.waitForResponse(r => r.url().includes('/rpc/lunch_body'));
    await refetch.finished();
    await page.waitForTimeout(300);
}

// Alice (from the IDS Center) starts a lunch, and Bob (from Rand Tower) joins it from the link.
async function lunchForTwo(newPerson) {
    const alice = await newPerson('alice', { home: 'IDS Center' });
    const bob = await newPerson('bob', { home: 'Rand Tower' });
    const url = await startLunch(alice.page);
    await bob.page.goto(url);
    await join(bob.page);
    await expect(alice.page.locator('#plan')).toContainText("Who's coming (2)");
    return { alice, bob, url };
}

test('start a lunch and join it from the link: the organizer sees it happen', async ({ newPerson }) => {
    const alice = await newPerson('alice', { home: 'IDS Center' });
    const bob = await newPerson('bob');
    const url = await startLunch(alice.page, 'Team lunch');
    await expect(alice.page.locator('#plan h1')).toHaveText('Team lunch');
    await expect(alice.page.locator('#plan')).toContainText(`Invite link ${url}`);

    await bob.page.goto(url);
    await join(bob.page);
    await expect(bob.page.locator('#plan h1')).toHaveText('Team lunch');
    await expect(whosComing(alice.page)).toContainText("Who's coming (2)");
    await expect(alice.page.locator('.activity')).toContainText(`${bob.username} joined`);

    // Bob has no building yet, so he says where he's starting from, and Alice sees it.
    await bob.page.getByLabel('from', { exact: true }).selectOption({ label: 'Rand Tower' });
    await expect(whosComing(alice.page).getByRole('listitem').filter({ hasText: bob.username })).toContainText('from Rand Tower');
    await expect(suggestions(alice.page).first()).toBeVisible();

    await bob.page.goto('/lunch');
    await expect(bob.page.getByRole('main').getByRole('link', { name: 'Team lunch' })).toBeVisible();
});

test('vote, and the organizer decides: the most votes wins, everyone sees where they are going and gets an email', async ({ newPerson, mail }) => {
    const { alice, bob } = await lunchForTwo(newPerson);
    const place = (await suggestions(bob.page).first().getByRole('link').first().textContent()).trim();
    const row = page => suggestions(page).filter({ hasText: place });

    await row(bob.page).getByRole('button', { name: 'Vote' }).click();
    await expect(row(bob.page).getByRole('button', { name: 'Voted' })).toHaveAttribute('aria-pressed', 'true');
    await expect(row(alice.page).getByRole('group', { name: `Votes from ${bob.username}` })).toBeVisible();

    // Bob's vote puts his place in the lead, so it's the one Alice's Decide now picks.
    await expect(alice.page.locator('#plan .decide')).toContainText(`If decided now: ${place}`);
    await alice.page.getByRole('button', { name: 'Decide now' }).click();
    const decision = bob.page.locator('#plan section').filter({ hasText: "We're going to" });
    await expect(decision.getByRole('heading', { name: place })).toBeVisible();
    await expect(decision.getByRole('listitem').filter({ hasText: bob.username })).toContainText(/\d+ min from Rand Tower · route/);
    const decided = await mail(bob.email, 'Lunch is at');
    expect(decided.Subject).toBe(`Lunch is at ${place}`);

    await alice.page.getByRole('button', { name: 'Reopen voting' }).click();
    await expect(bob.page.locator('#plan').getByRole('heading', { name: /^Where to\?/ })).toBeVisible();
});

test('SkywayHero picks: places that list everyone\'s dietary needs come first, and the top three are marked', async ({ newPerson, mail }) => {
    const alice = await newPerson('alice', { home: 'IDS Center' });
    const bob = await newPerson('bob', { home: 'Rand Tower' });
    await setNeeds(bob.page, 'Vegan');
    const url = await startLunch(alice.page, 'Test lunch', { skywayhero: true });
    await bob.page.goto(url);
    await join(bob.page);

    // Of the places within 10 minutes of both, these three list vegan options, nearest first.
    await expect(whereTo(alice.page)).toContainText('The group needs vegan options.');
    await expect(places(alice.page).filter({ hasText: /#\d pick/ }).getByRole('link')).toHaveText(['Marquette Greens', 'Gopher State Soup', 'Cedar & Sumac']);
    await expect(place(alice.page, 'Marquette Greens')).toContainText('#1 pick');
    await expect(place(alice.page, 'Crosswalk Tacos')).toContainText('No vegan option listed');
    await expect(whereTo(alice.page)).not.toContainText(bob.username);
    await expect(whereTo(bob.page).getByRole('button', { name: /^Vote/ })).toHaveCount(0);
    await expect(whereTo(bob.page).getByRole('button', { name: 'Decide now' })).toHaveCount(0);

    await expect(whereTo(alice.page).locator('.decide')).toContainText('If decided now: Marquette Greens');
    await alice.page.getByRole('button', { name: 'Decide now' }).click();
    const decision = bob.page.locator('#plan section').filter({ hasText: "We're going to" });
    await expect(decision.getByRole('heading', { name: 'Marquette Greens' })).toBeVisible();
    expect((await mail(bob.email, 'Lunch is at')).Subject).toBe('Lunch is at Marquette Greens');
    await expect(alice.page.getByRole('button', { name: 'Choose again' })).toBeVisible();
});

test('what someone is in the mood for and their budget reorder the places, warn without naming them, and stay private', async ({ newPerson }) => {
    const { alice, bob } = await lunchForTwo(newPerson);

    // Bob wants Mexican for $: Crosswalk Tacos suits both of them, so it goes to the top.
    await bob.page.getByLabel('In the mood for').selectOption({ label: 'Mexican' });
    await expect(places(alice.page).first().getByRole('link')).toHaveText('Crosswalk Tacos');
    await expect(place(alice.page, 'Marquette Greens')).toContainText('Not what 1 person is in the mood for');
    await bob.page.getByLabel('Budget').selectOption({ label: 'Up to $' });
    await expect(place(alice.page, 'Marquette Greens')).toContainText('Over budget for 1 person · Not what 1 person is in the mood for');
    await expect(place(alice.page, 'Crosswalk Tacos')).not.toContainText('Over budget');

    // Nothing is sushi for $, so nothing suits everyone, and the plan says so.
    await bob.page.getByLabel('In the mood for').selectOption({ label: 'Sushi' });
    await expect(whereTo(alice.page).getByRole('alert')).toHaveText('Nothing within 10 min suits everyone, so the places that suit the most people come first.');
    await expect(bob.page.getByLabel('In the mood for')).toHaveValue(/\d+/);

    // Alice sees where Bob starts, but not what he'd like, and the activity doesn't say.
    const bobsRow = whosComing(alice.page).getByRole('listitem').filter({ hasText: bob.username });
    await expect(bobsRow).toHaveText(/from Rand Tower/);
    await expect(bobsRow).not.toContainText(/Sushi|\$/);
    await expect(alice.page.locator('.activity')).not.toContainText(/mood|budget|Sushi|Mexican/i);
});

test('the organizer picks the place when starting a lunch, and can choose again from the suggestions', async ({ newPerson, consoleErrors }) => {
    const alice = await newPerson('alice', { home: 'IDS Center' });
    const bob = await newPerson('bob', { home: 'Rand Tower' });

    // Without a place, the form says so, and the same form then goes through.
    await alice.page.goto('/lunch');
    await alice.page.getByLabel('Day', { exact: true }).fill(nextWeekday());
    await alice.page.getByLabel("I'll pick").check();
    await alice.page.getByRole('button', { name: 'Start planning' }).click();
    await expect(alice.page.getByText('Pick a place, or let everyone vote.')).toBeVisible();
    await alice.page.getByRole('combobox', { name: /^Place/ }).selectOption({ label: 'Lakes Curry Kitchen · Ameriprise Financial Center' });
    const live = subscribed(alice.page);
    await alice.page.getByRole('button', { name: 'Start planning' }).click();
    await alice.page.waitForURL(/\/lunch\/[a-z0-9]+$/);
    await live;
    const url = new URL(alice.page.url()).pathname;
    await expect(alice.page.locator('#plan section').filter({ hasText: "We're going to" }).getByRole('heading', { name: 'Lakes Curry Kitchen' })).toBeVisible();

    await bob.page.goto(url);
    await expect(bob.page.getByRole('main')).toContainText(' at Lakes Curry Kitchen · 1 person so far');
    await join(bob.page);
    await expect(bob.page.locator('#plan section').filter({ hasText: "We're going to" }).getByRole('heading', { name: 'Lakes Curry Kitchen' })).toBeVisible();
    await expect(bob.page.getByRole('button', { name: 'Choose again' })).toHaveCount(0);

    // Choosing again lists the suggestions; only the organizer can pick, and nobody votes.
    await alice.page.getByRole('button', { name: 'Choose again' }).click();
    await expect(whereTo(bob.page)).toBeVisible();
    await expect(whereTo(bob.page).getByRole('button', { name: /^(Vote|Pick)/ })).toHaveCount(0);
    await place(alice.page, 'Gopher State Soup').getByRole('button', { name: 'Pick' }).click();
    await expect(bob.page.locator('#plan section').filter({ hasText: "We're going to" }).getByRole('heading', { name: 'Gopher State Soup' })).toBeVisible();
});

test("editing the plan's details keeps what you've typed while a live update arrives", async ({ newPerson }) => {
    const { alice, bob } = await lunchForTwo(newPerson);
    await alice.page.getByRole('button', { name: 'Edit details' }).click();
    const title = alice.page.getByRole('textbox', { name: 'Title' });
    await title.fill('Lunch, edited');

    // Bob votes while Alice is typing: her page refetches the plan, but keeps her edit.
    const updated = liveUpdate(alice.page);
    await suggestions(bob.page).first().getByRole('button', { name: 'Vote' }).click();
    await updated;
    await expect(title).toHaveValue('Lunch, edited');

    // Saving brings her page up to date, and Bob's follows.
    await alice.page.getByRole('button', { name: 'Save' }).click();
    await expect(alice.page.getByText('Details saved.')).toBeVisible();
    await expect(alice.page.getByRole('group', { name: `Votes from ${bob.username}` })).toBeVisible();
    await expect(bob.page.locator('#plan h1')).toHaveText('Lunch, edited');
});

test("invite someone by username from the suggestions, keeping what you've typed while a live update arrives", async ({ newPerson, mail }) => {
    const { alice, bob, url } = await lunchForTwo(newPerson);
    const carol = await newPerson('carol');
    const box = bob.page.getByLabel('Username or email to invite');
    const matches = bob.page.locator('#invitee-matches');

    // Key by key, as a person types: the suggestions come as they go.
    await box.pressSequentially(carol.username, { delay: 50 });
    await expect(matches.getByRole('button', { name: carol.username })).toBeVisible();

    // Alice votes while Bob is typing: his page refetches the plan, but keeps the box.
    const updated = liveUpdate(bob.page);
    await suggestions(alice.page).first().getByRole('button', { name: 'Vote' }).click();
    await updated;
    await expect(box).toHaveValue(carol.username);
    await expect(matches.getByRole('button', { name: carol.username })).toBeVisible();

    await matches.getByRole('button', { name: carol.username }).click();
    await expect(box).toHaveValue(carol.username);
    await bob.page.getByRole('button', { name: 'Invite', exact: true }).click();
    await expect(bob.page.getByText(`Invite sent to ${carol.username}.`)).toBeVisible();
    await expect(whosComing(alice.page)).toContainText(`Invited: ${carol.username}`);
    const invite = await mail(carol.email, `${bob.username} invited you to lunch`);
    expect(invite.HTML).toContain(url);

    // Someone already coming isn't suggested.
    const answered = bob.page.waitForResponse(r => r.url().includes('/rpc/lunch_invite_matches'));
    await box.pressSequentially(alice.username, { delay: 50 });
    await answered;
    await expect(matches.getByRole('button', { name: alice.username })).toHaveCount(0);
});

test('invite someone without an account by email', async ({ newPerson, mail }) => {
    const { bob, url } = await lunchForTwo(newPerson);
    const erin = `${unique('erin')}@example.com`;
    const box = bob.page.getByLabel('Username or email to invite');
    await box.pressSequentially(erin, { delay: 20 });
    await box.press('Enter');
    await expect(whosComing(bob.page)).toContainText(`Invited: ${erin}`);
    const invite = await mail(erin, `${bob.username} invited you to lunch`);
    expect(invite.HTML).toContain(url);
});

test('leave a lunch, and cancel one', async ({ newPerson }) => {
    const { alice, bob } = await lunchForTwo(newPerson);
    await bob.page.getByRole('button', { name: 'Leave this lunch' }).click();
    await expect(bob.page).toHaveURL('/lunch');
    await expect(whosComing(alice.page)).toContainText("Who's coming (1)");

    await alice.page.getByRole('button', { name: 'Cancel lunch' }).click();
    await expect(alice.page.locator('#plan')).toContainText('This lunch was cancelled.');
});
