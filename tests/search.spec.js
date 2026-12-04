// Search and Discover: results update as you type, the address bar keeps the search so it
// can be shared, and the category menu narrows it to a kind of place.
import { test, expect } from './fixtures.js';

test('results update as you type, and the address can be shared', async ({ page }) => {
    await page.goto('/places');
    await page.getByLabel('Search places').fill('ramen');
    const results = page.locator('#results');
    await expect(results.getByRole('link', { name: 'Riverfront Ramen' })).toBeVisible();
    await expect(page).toHaveURL('/places?q=ramen');

    await page.reload();
    await expect(results.getByRole('link', { name: 'Riverfront Ramen' })).toBeVisible();
    await results.getByRole('link', { name: 'Riverfront Ramen' }).click();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Riverfront Ramen');
});

test('the category menu narrows the results to a kind of place', async ({ page }) => {
    await page.goto('/places');
    await page.getByLabel('Category').selectOption('cafes');
    await expect(page).toHaveURL('/places?category=cafes');
    const results = page.locator('#results');
    await expect(results.getByRole('link', { name: 'Bean & Bridge Coffee' })).toBeVisible();
    await expect(results.getByRole('link', { name: 'Riverfront Ramen' })).toHaveCount(0);
});

test('Discover lists a kind of place', async ({ page }) => {
    await page.goto('/');
    await page.getByLabel('Search places').click();
    await page.getByRole('navigation', { name: 'Discover' }).getByRole('link', { name: 'Restaurants' }).click();
    await expect(page).toHaveURL('/places?category=restaurants');
    await expect(page.locator('#results').getByRole('link', { name: 'Second Floor Pho' })).toBeVisible();
});

test('buildings are in the results too', async ({ page }) => {
    await page.goto('/places?q=ids');
    await page.locator('#results').getByRole('link', { name: 'IDS Center' }).first().click();
    await expect(page).toHaveURL('/buildings/ids-center');
});

test('a search that finds nothing says so', async ({ page }) => {
    await page.goto('/places');
    await page.getByLabel('Search places').fill('zzzqqq');
    await expect(page.locator('#results')).toContainText('Nothing matches “zzzqqq”');
});

test('signed in with a building, results show walking times and routes from it', async ({ newPerson }) => {
    const { page } = await newPerson('walker', { home: 'IDS Center' });
    await page.goto('/places?q=pho');
    const pho = page.locator('#results li').filter({ hasText: 'Second Floor Pho' });
    await expect(pho).toContainText(/\d+ min walk/);
    await expect(pho.getByRole('link', { name: 'Find route' })).toHaveAttribute('href', '/route?start=ids-center&dest=gaviidae-common');
});
