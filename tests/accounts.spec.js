// Accounts: signing up, signing in with a username (in any case) or any of your email
// addresses, signing out, and changing your username, addresses and dietary needs.
import { test, expect, PASSWORD, unique, signIn, signOut } from './fixtures.js';

test('sign up, get a welcome email, then sign in with the username or the email', async ({ page, mail }) => {
    const username = unique('Dana');
    const email = `${username.toLowerCase()}@example.com`;
    await page.goto('/');
    await page.getByRole('banner').getByRole('link', { name: 'Join' }).click();
    await page.getByLabel('Username').fill(username);
    await page.getByLabel('Email').fill(email);
    await page.getByLabel('Password').fill(PASSWORD);
    await page.getByLabel('Where do you work?').selectOption({ label: 'Capella Tower' });
    await page.getByRole('button', { name: 'Create account' }).click();
    await expect(page.getByRole('button', { name: 'Account menu' })).toBeVisible();

    const welcome = await mail(email, 'Welcome to SkywayHero');
    expect(welcome.HTML).toContain(`Welcome, ${username}!`);

    await signOut(page);
    await signIn(page, username.toUpperCase());
    await expect(page.getByRole('button', { name: 'Account menu' })).toBeVisible();

    await signOut(page);
    await signIn(page, email);
    await expect(page.getByRole('button', { name: 'Account menu' })).toBeVisible();
});

test('a wrong password says so', async ({ page }) => {
    await signIn(page, 'alice', 'not-the-password');
    await expect(page.locator('#auth-msg')).toHaveText('Wrong username, email or password.');
    await expect(page).toHaveURL('/login');
});

test('sign-up refuses a username or an email that is taken', async ({ page, newPerson }) => {
    const taken = await newPerson('taken');
    await page.goto('/signup');
    await page.getByLabel('Username').fill(taken.username.toLowerCase());
    await page.getByLabel('Email').fill(`${unique('other')}@example.com`);
    await page.getByLabel('Password').fill(PASSWORD);
    await page.getByRole('button', { name: 'Create account' }).click();
    await expect(page.locator('#auth-msg')).toHaveText('That username is taken. Try another.');

    await page.getByLabel('Username').fill(unique('other'));
    await page.getByLabel('Email').fill(taken.email);
    await page.getByRole('button', { name: 'Create account' }).click();
    await expect(page.locator('#auth-msg')).toContainText("There's already an account with that email.");
});

test('a page that needs an account asks you to sign in, then takes you back', async ({ page, newPerson }) => {
    const { username } = await newPerson('erin');
    await page.goto('/account');
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Sign in to see your account');
    await page.getByRole('main').getByRole('link', { name: 'Sign in' }).click();
    await page.getByLabel('Username or email').fill(username);
    await page.getByLabel('Password').fill(PASSWORD);
    await page.getByRole('button', { name: 'Sign in' }).click();
    await expect(page).toHaveURL('/account');
    await expect(page.getByRole('textbox', { name: /^Username/ })).toHaveValue(username);
});

test('change your username', async ({ newPerson }) => {
    const { page } = await newPerson('frank');
    const renamed = unique('Francis');
    await page.goto('/account');
    await page.getByRole('textbox', { name: /^Username/ }).fill(renamed);
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByText('Saved.')).toBeVisible();

    await signOut(page);
    await signIn(page, renamed);
    await expect(page.getByRole('button', { name: 'Account menu' })).toBeVisible();
});

test('set your dietary needs, and untick one', async ({ newPerson }) => {
    const { page } = await newPerson('hana');
    await page.goto('/account');
    await page.getByLabel('Vegan').check();
    await page.getByLabel('Halal').check();
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByText('Saved.')).toBeVisible();

    await page.reload();
    await expect(page.getByLabel('Vegan')).toBeChecked();
    await expect(page.getByLabel('Halal')).toBeChecked();
    await expect(page.getByLabel('Kosher')).not.toBeChecked();

    await page.getByLabel('Halal').uncheck();
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByText('Saved.')).toBeVisible();
    await page.reload();
    await expect(page.getByLabel('Vegan')).toBeChecked();
    await expect(page.getByLabel('Halal')).not.toBeChecked();
});

test('add an email address, sign in with it, make it primary and remove the first one', async ({ newPerson }) => {
    const { page, username, email } = await newPerson('gwen');
    const work = `${username.toLowerCase()}@work.example.com`;
    await page.goto('/account');
    const emails = page.locator('#emails');
    await page.getByLabel('Email to add').fill(work);
    await page.getByRole('button', { name: 'Add' }).click();
    await expect(page.getByText('Added.')).toBeVisible();
    await expect(emails.getByRole('listitem').filter({ hasText: work })).toBeVisible();

    await signOut(page);
    await signIn(page, work);
    await expect(page.getByRole('button', { name: 'Account menu' })).toBeVisible();

    await page.goto('/account');
    await emails.getByRole('listitem').filter({ hasText: work }).getByRole('button', { name: 'Make primary' }).click();
    await expect(emails.getByRole('listitem').filter({ hasText: work })).toContainText('Primary');
    await emails.getByRole('listitem').filter({ hasText: email }).getByRole('button', { name: 'Remove' }).click();
    await expect(page.getByText('Removed.')).toBeVisible();
    await expect(emails.getByRole('listitem')).toHaveCount(1);

    await signOut(page);
    await signIn(page, email);
    await expect(page.locator('#auth-msg')).toHaveText('Wrong username, email or password.');
});
