// Errors: a page load that fails gets a plain page (static/errors/) instead of PostgREST's
// JSON; an htmx request that fails keeps the JSON and shows a short toast; and an expired
// session sends you to sign in. ("Back in a moment", while the database restarts, isn't
// covered: it needs PostgREST stopped.)
import { test, expect } from './fixtures.js';

test('an address that matches nothing gets the Not found page', async ({ page, consoleErrors }) => {
    consoleErrors.allow(/status of 404/);
    const res = await page.goto('/no-such-page');
    expect(res.status()).toBe(404);
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Not found');
});

test("PostgREST's errors are a page for a page load, and JSON for htmx", async ({ request }) => {
    const noSuchFunction = '/rpc/place?slug=x&extra=1';
    const page = await request.get(noSuchFunction);
    expect(page.status()).toBe(404);
    expect(await page.text()).toContain('<h1>Not found</h1>');

    const htmx = await request.get(noSuchFunction, { headers: { 'HX-Request': 'true' } });
    expect(htmx.status()).toBe(404);
    expect((await htmx.json()).code).toBe('PGRST202');

    const notANumber = await request.post('/rpc/review_delete', { form: { id: 'x' } });
    expect(notANumber.status()).toBe(400);
    expect(await notANumber.text()).toContain('<h1>Something went wrong</h1>');
});

test('an htmx request that fails shows a toast, with the database message on localhost', async ({ newPerson, consoleErrors }) => {
    const { page } = await newPerson('someone');
    await page.goto('/reviews');
    consoleErrors.allow(/\b400\b/);  // the browser's and htmx's own notes of the failed request
    await page.evaluate(() => htmx.ajax('POST', '/rpc/review_delete', { values: { id: 'x' }, swap: 'none' }));
    await expect(page.getByText('invalid input syntax for type bigint: "x"')).toBeVisible();
});

test('an expired session sends you to sign in, and clears the cookie', async ({ page, context, baseURL }) => {
    await context.addCookies([{ name: 'jwt', value: 'expired.or.forged', url: baseURL }]);
    await page.goto('/account');
    await expect(page).toHaveURL('/login?next=/account');
    expect((await context.cookies()).map(c => c.name)).not.toContain('jwt');
});

test('an expired session sends an htmx request to sign in too', async ({ newPerson, baseURL }) => {
    const { page } = await newPerson('someone');
    await page.goto('/account');
    await page.context().addCookies([{ name: 'jwt', value: 'expired.or.forged', url: baseURL }]);
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page).toHaveURL('/login');
});
