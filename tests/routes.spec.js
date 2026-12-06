// Walking routes through the skyways and tunnels. Which buildings a route goes through can
// depend on the time of day (it avoids buildings that are closed now when it can), so these
// tests check where routes start and end, and the one tunnel that is always open. A step in a
// building that is closed now ends with a "Closed now" badge, so they don't match a step's whole text.
import { test, expect } from './fixtures.js';

test('pick where to start and where to go', async ({ page }) => {
    await page.goto('/route');
    await page.getByRole('combobox', { name: /^From/ }).selectOption({ label: 'IDS Center' });
    await page.getByRole('combobox', { name: /^To/ }).selectOption({ label: 'Minneapolis City Hall' });
    await page.getByRole('button', { name: 'Find route' }).click();
    await expect(page).toHaveURL('/route?start=ids-center&dest=city-hall');

    await expect(page.getByRole('heading', { name: /^Route/ })).toContainText(/About \d+ min · \d+ skyways?/);
    const steps = page.locator('main ol > li');
    await expect(steps.first()).toContainText('Start in IDS Center');
    await expect(steps.last()).toContainText('Minneapolis City Hall');
});

test('a route along a tunnel passes the buildings that open onto it', async ({ page }) => {
    // City Hall and the Grain Exchange open onto this tunnel at junctions (data.junctions).
    await page.goto('/route?start=federal-courthouse&dest=jerry-haaf-memorial-garage');
    const steps = page.locator('main ol');
    await expect(steps).toContainText('Cross the tunnel under 4th Ave S, then the tunnel under the alley to Jerry Haaf Memorial Garage');
    await expect(steps.getByRole('link', { name: 'Minneapolis City Hall', exact: true })).toHaveCount(0);
    await expect(steps.getByRole('link', { name: 'Grain Exchange', exact: true })).toHaveCount(0);

    // From the other side, City Hall is on the way.
    await page.goto('/route?start=government-center&dest=jerry-haaf-memorial-garage');
    await expect(page.locator('main ol').getByRole('link', { name: 'Minneapolis City Hall', exact: true })).toBeVisible();
});

test('signed in, a route starts from your building', async ({ newPerson }) => {
    const { page } = await newPerson('walker', { home: 'Rand Tower' });
    await page.goto('/buildings/city-hall');
    await page.getByRole('link', { name: 'Find route' }).click();
    await expect(page.getByRole('combobox', { name: /^From/ })).toHaveValue('rand-tower');
    await expect(page.locator('main ol > li').first()).toContainText('Start in Rand Tower');
});
