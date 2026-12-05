// The admin pages: only admins get in; they add, edit and close places, and see the stats.
// (Suggested edits are in suggestions.spec.js.)
import { test, expect, PASSWORD, addPlace } from './fixtures.js';

test('the admin pages ask you to sign in, and keep out people who are not admins', async ({ page, newPerson, consoleErrors }) => {
    await page.goto('/admin');
    await expect(page).toHaveURL('/login?next=/admin');
    await page.getByLabel('Username or email').fill('alice');
    await page.getByLabel('Password').fill(PASSWORD);
    await page.getByRole('button', { name: 'Sign in' }).click();
    await expect(page).toHaveURL('/admin');
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Admin');

    consoleErrors.allow(/status of 403/);
    const { page: someone } = await newPerson('someone');
    const res = await someone.goto('/admin/suggestions');
    expect(res.status()).toBe(403);
    await expect(someone.getByRole('heading', { level: 1 })).toHaveText('Admins only');
});

test('add a place, find it, edit it (price and dietary options), then close it', async ({ admin, page, consoleErrors }) => {
    const { name, slug } = await addPlace(admin, { building: 'Capella Tower', category: 'Soup' });
    await expect(admin.getByRole('heading', { level: 1 })).toHaveText(name);
    await expect(admin.getByRole('main')).toContainText('Soup');
    await expect(admin.getByRole('main').getByRole('link', { name: 'Capella Tower' })).toBeVisible();

    await page.goto('/places');
    await page.getByLabel('Search places').fill(name);
    await expect(page.locator('#results').getByRole('link', { name })).toBeVisible();

    await admin.getByRole('link', { name: 'Edit', exact: true }).click();
    await expect(admin).toHaveURL(`/admin/places/${slug}`);
    await admin.getByLabel('Description').fill('Six soups a day, and bread.');
    await expect(admin.getByLabel('Price').locator('option')).toHaveText(['Not set', '$', '$$', '$$$']);
    await admin.getByLabel('Price').selectOption('$$');
    await admin.getByLabel('Vegan').check();
    await admin.getByLabel('Gluten-free').check();
    await admin.getByRole('button', { name: 'Save' }).click();
    await expect(admin).toHaveURL(`/places/${slug}`);
    await expect(admin.getByRole('main')).toContainText('Six soups a day, and bread.');
    await expect(admin.getByRole('main')).toContainText('Soup · $$');

    await admin.getByRole('link', { name: 'Edit', exact: true }).click();
    await expect(admin.getByLabel('Vegan')).toBeChecked();
    await expect(admin.getByLabel('Gluten-free')).toBeChecked();
    await expect(admin.getByLabel('Halal')).not.toBeChecked();
    await admin.getByRole('button', { name: 'Mark as closed' }).click();
    await expect(admin).toHaveURL('/places');
    consoleErrors.allow(/status of 404/);
    const res = await page.goto(`/places/${slug}`);
    expect(res.status()).toBe(404);
});

test('when two admins edit a place at once, the second save is refused', async ({ admin, signInAs }) => {
    const { slug } = await addPlace(admin);
    const other = await signInAs('alice');

    for (const page of [admin, other]) await page.goto(`/admin/places/${slug}`);
    await admin.getByLabel('Description').fill('First.');
    await admin.getByRole('button', { name: 'Save' }).click();
    await expect(admin).toHaveURL(`/places/${slug}`);

    await other.getByLabel('Description').fill('Second.');
    await other.getByRole('button', { name: 'Save' }).click();
    await expect(other.locator('#edit-msg')).toContainText('Someone else saved this place while you were editing.');

    // Take the test's place off the listings again.
    await admin.goto(`/admin/places/${slug}`);
    await admin.getByRole('button', { name: 'Mark as closed' }).click();
    await expect(admin).toHaveURL('/places');
});

test('the stats page shows usage and endpoints', async ({ admin }) => {
    await admin.goto('/admin/stats');
    await expect(admin.getByRole('heading', { level: 1 })).toHaveText('Stats');
    await expect(admin.getByRole('heading', { name: 'People and lunches' })).toBeVisible();
    await expect(admin.getByRole('heading', { name: 'Endpoints, last 7 days' })).toBeVisible();
});
