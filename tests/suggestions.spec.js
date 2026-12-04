// Suggested edits: people report what's wrong with a place, a skyway, a building or a review,
// and an admin applies the change, marks it done or rejects it. Every report carries a note
// no other test uses, to find it in the admins' queue.
import { test, expect, unique, addPlace } from './fixtures.js';

// Fill in the Suggest an edit form that's open on the page, and send it. A review has only
// one problem (it's reported), so there's nothing to choose: report(page, null, note).
async function report(page, problem, note, { closedUntil } = {}) {
    if (problem) await page.getByRole('radio', { name: problem, exact: true }).check();
    if (closedUntil) await page.getByLabel('Closed until').fill(closedUntil);
    await page.getByRole('textbox', { name: /^(Anything to add|What's wrong with it)\?/ }).fill(note);
    await page.getByRole('button', { name: 'Send to the admins' }).click();
    await expect(page.getByRole('heading', { name: 'Thanks!' })).toBeVisible();
}

// The report with this note, in the admins' queue.
async function queued(admin, note) {
    await admin.goto('/admin/suggestions');
    const row = admin.locator('#suggestions li').filter({ hasText: note });
    await expect(row).toBeVisible();
    return row;
}

// A day as the date input wants it, some days from now.
function inDays(n) {
    const day = new Date();
    day.setDate(day.getDate() + n);
    return day.toISOString().slice(0, 10);
}

test('signed out, Suggest an edit asks you to sign in', async ({ page }) => {
    await page.goto('/places/second-floor-pho');
    await page.getByRole('link', { name: 'Suggest an edit' }).click();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Sign in to suggest an edit');
});

test('a skyway reported closed sends routes around it, until it is reported open again', async ({ newPerson, admin }) => {
    const { page } = await newPerson('reporter');
    const skyway = 'Report a problem with the skyway to Medical Arts Building';
    const route = async () => {
        await page.goto('/route?start=ids-center&dest=medical-arts');
        return page.getByRole('heading', { name: /^Route/ }).textContent();
    };
    const direct = await route();

    // Closed for two days, so a run that fails halfway doesn't leave it closed for long.
    const closed = unique('closed for repairs ');
    await page.goto('/buildings/ids-center');
    await page.getByRole('link', { name: skyway }).click();
    await report(page, "It's closed", closed, { closedUntil: inDays(2) });
    const row = await queued(admin, closed);
    await row.getByRole('button', { name: 'Close the skyway' }).click();
    await expect(admin.getByText('Applied.')).toBeVisible();
    await expect(row).toHaveCount(0);
    expect(await route(), 'the route goes around the closed skyway').not.toBe(direct);

    const reopened = unique('open again ');
    await page.goto('/buildings/ids-center');
    await page.getByRole('link', { name: skyway }).click();
    await report(page, "It's open again", reopened);
    await (await queued(admin, reopened)).getByRole('button', { name: 'Reopen the skyway' }).click();
    await expect(admin.getByText('Applied.')).toBeVisible();
    expect(await route(), 'the route uses the skyway again').toBe(direct);
});

test('a place reported closed for good is taken off once an admin applies it', async ({ newPerson, admin, consoleErrors }) => {
    const { slug } = await addPlace(admin);
    const { page } = await newPerson('reporter');
    await page.goto(`/places/${slug}`);
    await page.getByRole('link', { name: 'Suggest an edit' }).click();
    const note = unique('gone ');
    await report(page, "It's closed for good", note);
    await (await queued(admin, note)).getByRole('button', { name: 'Mark the place closed' }).click();
    await expect(admin.getByText('Applied.')).toBeVisible();

    consoleErrors.allow(/status of 404/);
    const res = await page.goto(`/places/${slug}`);
    expect(res.status()).toBe(404);
});

test('a reported review is removed once an admin applies it', async ({ newPerson, admin }) => {
    const writer = await newPerson('writer');
    const review = unique('Terrible service ');
    await writer.page.goto('/places/twin-spoon-diner');
    await writer.page.locator('label[for=rate-1]').click();
    await writer.page.getByLabel('Your review').fill(review);
    await writer.page.getByRole('button', { name: 'Post review' }).click();
    await expect(writer.page.getByText('Review saved. Thanks!')).toBeVisible();

    const { page } = await newPerson('reporter');
    await page.goto('/places/twin-spoon-diner');
    await page.getByRole('link', { name: `Report ${writer.username}'s review` }).click();
    const note = unique('not about the food ');
    await report(page, null, note);
    await (await queued(admin, note)).getByRole('button', { name: 'Remove the review' }).click();
    await expect(admin.getByText('Applied.')).toBeVisible();

    await page.goto('/places/twin-spoon-diner');
    await expect(page.locator('#reviews')).not.toContainText(review);
});

test('an admin can mark a suggestion done, or reject it', async ({ newPerson, admin }) => {
    const { page } = await newPerson('reporter');
    const hours = unique('opens at 6 now ');
    const other = unique('no idea ');
    for (const [problem, note] of [['The skyway hours are wrong', hours], ['Something else', other]]) {
        await page.goto('/buildings/ids-center');
        await page.getByRole('link', { name: 'Suggest an edit' }).click();
        await report(page, problem, note);
    }

    const done = await queued(admin, hours);
    await done.getByRole('button', { name: 'Mark done' }).click();
    await expect(done).toHaveCount(0);
    const rejected = await queued(admin, other);
    await rejected.getByRole('button', { name: 'Reject' }).click();
    await expect(rejected).toHaveCount(0);
});
