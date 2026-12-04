// Place and building pages: what a place is and where, a building's skyway hours and the
// buildings its skyways lead to.
import { test, expect } from './fixtures.js';

test('a place shows what it is, where, its reviews and a route there', async ({ page }) => {
    await page.goto('/places/second-floor-pho');
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Second Floor Pho');
    await expect(page.getByRole('main')).toContainText('Asian · $ · Skyway level in Gaviidae Common');
    await expect(page.getByRole('heading', { name: /^Reviews/ })).toBeVisible();
    await expect(page.locator('#reviews')).toContainText('Fastest pho downtown.');

    await page.getByRole('link', { name: 'Find route' }).click();
    await expect(page).toHaveURL('/route?dest=gaviidae-common');
    await expect(page.getByRole('combobox', { name: /^To/ })).toHaveValue('gaviidae-common');

    await page.goto('/places/second-floor-pho');
    await page.getByRole('main').getByRole('link', { name: 'Gaviidae Common' }).click();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Gaviidae Common');
});

test('a building shows its skyway hours and where its skyways go', async ({ page }) => {
    await page.goto('/buildings/ids-center');
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('IDS Center');

    const hours = page.locator('section').filter({ has: page.getByRole('heading', { name: /^Skyway hours/ }) });
    await expect(hours.getByRole('row')).toHaveCount(7);
    await expect(hours.getByRole('heading')).toContainText(/Open now|Closed now/);

    const connects = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Connects to' }) });
    const baker = connects.getByRole('listitem').filter({ hasText: 'Baker Center' });
    await expect(baker).toContainText('over Marquette Ave');
    await expect(baker).toContainText(/\d+ min/);
    await baker.getByRole('link', { name: 'Baker Center', exact: true }).click();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Baker Center');
});

test('a building on a tunnel connects to the next building along it', async ({ page }) => {
    // City Hall opens onto the tunnel from the Federal Courthouse to the Haaf garage at a
    // junction (data.junctions): its list looks through the junction to the buildings.
    await page.goto('/buildings/city-hall');
    const connects = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Connects to' }) });
    await expect(connects.getByRole('link', { name: 'Jerry Haaf Memorial Garage', exact: true })).toBeVisible();
});

test("a place or building that doesn't exist is Not found", async ({ page, consoleErrors }) => {
    consoleErrors.allow(/status of 404/);
    for (const path of ['/places/no-such-place', '/buildings/no-such-building']) {
        const res = await page.goto(path);
        expect(res.status(), path).toBe(404);
        await expect(page.getByRole('heading', { level: 1 })).toHaveText('Not found');
    }
});
