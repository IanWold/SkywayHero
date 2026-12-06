// What the tests share: people to sign in as, the email Mailpit caught, a few steps many
// tests take, and a check that fails a test on any error in the browser's console.
//
// Tests read the sample data (buildings, routes, places, Alice the admin) but make
// whatever they change: new people, their own lunches, reviews and places. So they can run
// side by side, and again, without scripts/reset.
import { test as base, expect } from '@playwright/test';

export { expect };

// The sample accounts' password (sql/seed/sample.sql); new people get it too.
export const PASSWORD = 'skyway-demo';

const MAILPIT = process.env.MAILPIT || 'http://localhost:8025';

// A name no other test, or earlier run, has used. Letters and digits, so it's a username.
export function unique(prefix) {
    return prefix + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
}

// The next weekday, as the date input wants it. Most of the skyway is closed at weekends,
// so a lunch then would have nothing to suggest.
export function nextWeekday() {
    const day = new Date();
    do day.setDate(day.getDate() + 1); while (day.getDay() === 0 || day.getDay() === 6);
    const pad = n => String(n).padStart(2, '0');
    return `${day.getFullYear()}-${pad(day.getMonth() + 1)}-${pad(day.getDate())}`;
}

export async function signIn(page, login, password = PASSWORD) {
    await page.goto('/login');
    await page.getByLabel('Username or email').fill(login);
    await page.getByLabel('Password').fill(password);
    await page.getByRole('button', { name: 'Sign in' }).click();
}

export async function signOut(page) {
    await page.getByRole('button', { name: 'Account menu' }).click();
    await page.getByRole('menuitem', { name: 'Sign out' }).click();
    await expect(page.getByRole('banner').getByRole('link', { name: 'Sign in' })).toBeVisible();
}

// Resolves once a lunch plan's page has subscribed to its live updates (Mercure has answered
// the page's EventSource). Start waiting before the page loads. An update sent before then
// never reaches the page, so wait for this before someone else changes the plan.
export function subscribed(page) {
    return page.waitForResponse(r => r.url().includes('/.well-known/mercure'));
}

// Start a lunch on the next weekday and return its address, once the plan's page follows its
// live updates. Everyone votes on the place, unless SkywayHero is to pick it, or the organizer
// picks a place (as the menu shows it: 'Lakes Curry Kitchen · Ameriprise Financial Center').
export async function startLunch(page, title = 'Test lunch', { skywayhero = false, place } = {}) {
    await page.goto('/lunch');
    await page.getByLabel("What's the occasion?").fill(title);
    await page.getByLabel('Day', { exact: true }).fill(nextWeekday());
    if (skywayhero) await page.getByLabel('SkywayHero automatically chooses').check();
    if (place) {
        await page.getByLabel("I'll pick").check();
        await page.getByRole('combobox', { name: /^Place/ }).selectOption({ label: place });
    }
    const live = subscribed(page);
    await page.getByRole('button', { name: 'Start planning' }).click();
    await page.waitForURL(/\/lunch\/[a-z0-9]+$/);
    await live;
    return new URL(page.url()).pathname;
}

// A place an admin adds, for a test that changes one: { name, slug }.
export async function addPlace(admin, { building = 'IDS Center', category = 'Soup' } = {}) {
    const name = unique('Test Soup ');
    await admin.goto('/admin/places/new');
    await admin.getByLabel('Name', { exact: true }).fill(name);
    await admin.getByLabel('Building').selectOption({ label: building });
    await admin.getByLabel('Category').selectOption({ label: category });
    await admin.getByRole('button', { name: 'Save' }).click();
    await admin.waitForURL(url => url.pathname.startsWith('/places/'));
    return { name, slug: new URL(admin.url()).pathname.split('/').pop() };
}

// Watch a browser context: errors in its console fail the test, and it says yes to every
// confirm dialog (hx-confirm).
function watch(context, errors, who) {
    context.on('console', m => { if (m.type() === 'error') errors.push(`${who}: ${m.text()}`); });
    context.on('weberror', e => errors.push(`${who}: ${e.error().message}`));
    context.on('dialog', d => d.accept());
}

export const test = base.extend({
    // Errors in the browser's console, from every page the test opens. A test that expects
    // one says so: consoleErrors.allow(/status of 400/).
    consoleErrors: [async ({}, use) => {
        const seen = [], allowed = [];
        await use({ push: m => seen.push(m), allow: pattern => allowed.push(pattern) });
        expect(seen.filter(m => !allowed.some(p => p.test(m))), 'errors in the browser console').toEqual([]);
    }, { auto: true }],

    // The test's own page, signed out.
    context: async ({ context, consoleErrors }, use) => {
        watch(context, consoleErrors, 'page');
        await use(context);
    },

    // Someone new, signed in in a browser of their own: { page, username, email }. Signs up
    // through the form, so each test has people no other test touches.
    //   const bob = await newPerson('bob', { home: 'Rand Tower' });
    newPerson: async ({ browser, consoleErrors }, use) => {
        const contexts = [];
        await use(async (name = 'someone', { home } = {}) => {
            const context = await browser.newContext();
            contexts.push(context);
            watch(context, consoleErrors, name);
            const page = await context.newPage();
            const username = unique(name);
            const email = `${username.toLowerCase()}@example.com`;
            await page.goto('/signup');
            await page.getByLabel('Username').fill(username);
            await page.getByLabel('Email').fill(email);
            await page.getByLabel('Password').fill(PASSWORD);
            if (home) await page.getByLabel('Where do you work?').selectOption({ label: home });
            await page.getByRole('button', { name: 'Create account' }).click();
            await page.waitForURL('/');
            return { page, username, email };
        });
        for (const context of contexts) await context.close();
    },

    // One of the sample accounts, signed in in a browser of its own.
    //   const alice = await signInAs('alice');
    signInAs: async ({ browser, consoleErrors }, use) => {
        const contexts = [];
        await use(async login => {
            const context = await browser.newContext();
            contexts.push(context);
            watch(context, consoleErrors, login);
            const page = await context.newPage();
            await signIn(page, login);
            await page.waitForURL('/');
            return page;
        });
        for (const context of contexts) await context.close();
    },

    // Alice, the sample admin.
    admin: async ({ signInAs }, use) => {
        await use(await signInAs('alice'));
    },

    // The newest email to an address, once the outbox has sent it: { Subject, HTML, Text }.
    //   const email = await mail('erin@example.com', 'invited you to lunch');
    mail: async ({ playwright }, use) => {
        const mailpit = await playwright.request.newContext({ baseURL: MAILPIT });
        await use(async (to, subject) => {
            const query = `to:"${to}"` + (subject ? ` subject:"${subject}"` : '');
            let id;
            await expect.poll(async () => {
                const res = await mailpit.get('/api/v1/search', { params: { query } });
                id = (await res.json()).messages?.[0]?.ID;
                return id;
            }, { message: `an email to ${to}: ${subject}`, timeout: 30_000 }).toBeTruthy();
            return (await mailpit.get(`/api/v1/message/${id}`)).json();
        });
        await mailpit.dispose();
    },
});
