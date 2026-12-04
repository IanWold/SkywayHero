// Reviews: rating a place with the stars, changing the review and deleting it, and your
// reviews listed together. Each test deletes the review it writes, so the sample places
// stay as they are.
import { test, expect, PASSWORD } from './fixtures.js';

test('rate a place, change the review, then delete it', async ({ newPerson }) => {
    const { page, username } = await newPerson('rater');
    await page.goto('/places/skyline-sandwich');
    const reviews = page.locator('#reviews');
    const mine = reviews.getByRole('listitem').filter({ hasText: username });

    await page.locator('label[for=rate-4]').click();
    await page.getByLabel('Your review').fill('Good turkey club.');
    await page.getByRole('button', { name: 'Post review' }).click();
    await expect(page.getByText('Review saved. Thanks!')).toBeVisible();
    await expect(mine).toContainText('Good turkey club.');
    await expect(mine.getByRole('img', { name: '4 out of 5' })).toBeVisible();

    await page.goto('/reviews');
    await expect(page.getByRole('main')).toContainText('Skyline Sandwich Co.');
    await expect(page.getByRole('main')).toContainText('Good turkey club.');

    await page.goto('/places/skyline-sandwich');
    await page.locator('label[for=rate-2]').click();
    await page.getByLabel('Your review').fill('The bread was stale today.');
    await page.getByRole('button', { name: 'Update review' }).click();
    await expect(mine).toContainText('The bread was stale today.');
    await expect(mine.getByRole('img', { name: '2 out of 5' })).toBeVisible();

    await page.getByRole('button', { name: 'Delete my review' }).click();
    await expect(page.getByText('Review deleted.')).toBeVisible();
    await expect(mine).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Post review' })).toBeVisible();
});

test('signed out, a place asks you to sign in to rate it, then brings you back', async ({ page, newPerson }) => {
    const { username } = await newPerson('rater');
    await page.goto('/places/skyline-sandwich');
    await expect(page.getByRole('button', { name: 'Post review' })).toHaveCount(0);
    await page.locator('#reviews').getByRole('link', { name: 'Sign in' }).click();
    await page.getByLabel('Username or email').fill(username);
    await page.getByLabel('Password').fill(PASSWORD);
    await page.getByRole('button', { name: 'Sign in' }).click();
    await expect(page).toHaveURL('/places/skyline-sandwich');
    await expect(page.getByRole('button', { name: 'Post review' })).toBeVisible();
});
