// End-to-end check in real browsers: search as you type, then two people planning one
// lunch, with htmx swaps, toasts and live updates over SSE (Mercure), including an edit
// of the plan's details that a live update mustn't wipe.
//
// Needs the stack running with the sample data (SEED=true, the default). It adds a
// lunch plan and a review; scripts/reset --yes cleans up.
//
//   cd tests/browser && npm install && npx playwright install chromium
//   npm test                                   # against https://localhost
//   BASE=http://localhost:8081 npm test        # e.g. the Railway simulation (tests/railway-sim)
//   SCREENSHOTS=shots npm test                 # also save full-page screenshots to ./shots
import { chromium } from 'playwright';
import { mkdirSync } from 'node:fs';

const BASE = process.env.BASE || 'https://localhost';
const SHOTS = process.env.SCREENSHOTS;
if (SHOTS) mkdirSync(SHOTS, { recursive: true });

const errors = [];
const ok = (...a) => console.log('ok  ', ...a);
const browser = await chromium.launch();
const context = (width = 1280, height = 900) => browser.newContext({ ignoreHTTPSErrors: true, viewport: { width, height } });
const shot = (page, name) => SHOTS && page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage: true });

async function signIn(email) {
  const page = await (await context()).newPage();
  page.on('console', m => { if (m.type() === 'error') errors.push(`${email}: ${m.text()}`); });
  page.on('pageerror', e => errors.push(`${email}: ${e.message}`));
  await page.goto(`${BASE}/login?next=/lunch`);
  await page.fill('input[name=email]', email);
  await page.fill('input[name=password]', 'skyway-demo');
  await page.click('form[hx-post="/rpc/login"] button[type=submit]');
  // match the path exactly: /login?next=/lunch also ends in "/lunch"
  await page.waitForURL(u => u.pathname === '/lunch');
  return page;
}

try {
  // Search updates as you type (in the top bar's search box) and keeps the address bar
  // shareable; the category menu narrows it to a kind of place
  const anon = await (await context()).newPage();
  anon.on('pageerror', e => errors.push(`anon: ${e.message}`));
  await anon.goto(`${BASE}/places`);
  await anon.fill('#search', 'ramen');
  await anon.waitForFunction(() => document.querySelector('#results .places a')?.textContent.includes('Ramen'));
  ok('search as you type; address bar:', new URL(anon.url()).pathname + new URL(anon.url()).search);
  await anon.fill('#search', '');
  await anon.selectOption('#filters select[name=category]', 'cafes');
  await anon.waitForFunction(() => location.search === '?category=cafes');
  ok('category menu:', new URL(anon.url()).pathname + new URL(anon.url()).search);
  await shot(anon, 'places');

  // Alice starts a lunch on the next weekday: at weekends most of the skyway is closed,
  // so there would be nothing to suggest
  const alice = await signIn('alice@example.com');
  const day = new Date();
  do day.setDate(day.getDate() + 1); while (day.getDay() === 0 || day.getDay() === 6);
  await alice.fill('input[name=title]', 'Browser test lunch');
  await alice.fill('input[name=day]', `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`);
  await alice.selectOption('select[name=max_walk]', '15');
  await alice.click('form[hx-post="/rpc/lunch_create"] button');
  await alice.waitForURL(/\/lunch\/[a-z0-9]+$/);
  const planUrl = alice.url();
  await alice.waitForSelector('#plan h1');
  ok('plan created:', planUrl);

  // Bob opens the link, sees the invite card, joins
  const bob = await signIn('bob@example.com');
  await bob.goto(planUrl);
  await bob.click('text=Join this lunch');
  await bob.waitForSelector('#plan h1');
  ok('bob joined from the link');

  // Alice's page updates by itself over SSE
  await alice.waitForFunction(() => document.querySelector('#plan')?.textContent.includes("Who's coming (2)"), null, { timeout: 8000 });
  ok('live update: alice sees bob join');

  await bob.selectOption('#plan select[name=building_id]', { label: 'Rand Tower' });
  await alice.waitForFunction(() => [...document.querySelectorAll('#plan section')]
    .find(s => s.querySelector('h2')?.textContent.startsWith("Who's coming"))?.textContent.includes('from Rand Tower'), null, { timeout: 8000 });
  ok('live update: alice sees bob start from Rand Tower');

  // Alice opens the details in the header, and keeps what she's typed while Bob votes;
  // saving brings her page up to date
  const sugg = '#plan li:has(button[hx-post="/rpc/lunch_vote"])';
  await alice.click('#plan button[aria-label="Edit details"]');
  await alice.fill('#plan .plan-edit input[name=title]', 'Browser test lunch, edited');
  const first = (await bob.textContent(`${sugg} a`)).trim();
  await bob.click(`${sugg} >> nth=0 >> button[hx-post="/rpc/lunch_vote"]`);
  await bob.waitForSelector(`${sugg} button[aria-pressed="true"]`);
  await alice.waitForTimeout(2000);  // the live update arrives in well under a second
  if (await alice.inputValue('#plan .plan-edit input[name=title]') !== 'Browser test lunch, edited') {
    throw new Error('a live update wiped the open edit');
  }
  ok('live update kept the open edit');
  await alice.click('#plan .plan-edit button[type=submit]');
  await alice.waitForFunction(() => document.querySelector('#plan h1')?.textContent === 'Browser test lunch, edited');
  await bob.waitForFunction(() => document.querySelector('#plan h1')?.textContent === 'Browser test lunch, edited', null, { timeout: 8000 });
  ok('details saved; live update: bob sees the new title');

  // Bob's vote, which came in while Alice was editing
  await alice.waitForFunction(([sel, name]) => [...document.querySelectorAll(sel)]
    .some(li => li.textContent.includes(name) && li.querySelector('[aria-label="Votes from Bob"]')), [sugg, first], { timeout: 8000 });
  ok('alice sees bob vote for', first);

  // Toast from an HX-Trigger header
  await bob.fill('form[hx-post="/rpc/lunch_invite"] input[name=email]', 'carol@example.com');
  await bob.click('form[hx-post="/rpc/lunch_invite"] button');
  await bob.waitForSelector('.toast');
  ok('toast:', (await bob.textContent('.toast')).trim());

  // Alice picks; Bob sees the decision and his walk
  alice.once('dialog', d => d.accept());
  await alice.click(`${sugg}:has-text("${first}") button[hx-post="/rpc/lunch_decide"]`);
  const decided = '#plan section:has-text("We\'re going to") h2';
  await bob.waitForSelector(decided, { timeout: 8000 });
  ok('live update: decided on', (await bob.textContent(decided)).trim());
  await shot(alice, 'lunch');

  // Rate a place with the star input
  await bob.goto(`${BASE}/places/second-floor-pho`);
  await bob.click('label[for=rate-5]');
  await bob.fill('textarea[name=body]', 'Tested from a browser.');
  await bob.click('form[hx-post="/rpc/review_save"] button[type=submit]');
  await bob.waitForSelector('text=Update review');
  ok('review saved');

  if (SHOTS) {
    for (const [path, name] of [['/', 'home'], ['/places?category=restaurants', 'restaurants'], ['/buildings/ids-center', 'building'],
                                ['/route?start=rand-tower&dest=city-hall', 'route'], ['/places/second-floor-pho', 'place']]) {
      await bob.goto(BASE + path);
      await shot(bob, name);
    }
    const phone = await (await context(390, 844)).newPage();
    await phone.goto(`${BASE}/lunch`);
    await shot(phone, 'lunch-phone');
  }
} catch (e) {
  console.error('FAIL', e.message);
  process.exitCode = 1;
} finally {
  if (errors.length) {
    console.error('FAIL browser console errors:', errors);
    process.exitCode = 1;
  }
  await browser.close();
}
