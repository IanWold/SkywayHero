// End-to-end check in real browsers: search as you type, then two people planning one
// lunch, with htmx swaps, toasts and live updates over SSE (Mercure).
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
  await page.click('form button[type=submit]');
  // match the path exactly: /login?next=/lunch also ends in "/lunch"
  await page.waitForURL(u => u.pathname === '/lunch');
  return page;
}

try {
  // Search updates as you type and keeps the address bar shareable
  const anon = await (await context()).newPage();
  anon.on('pageerror', e => errors.push(`anon: ${e.message}`));
  await anon.goto(`${BASE}/places`);
  await anon.fill('input[name=q]', 'ramen');
  await anon.waitForFunction(() => document.querySelector('#results .place-name')?.textContent.includes('Ramen'));
  ok('search as you type; address bar:', new URL(anon.url()).pathname + new URL(anon.url()).search);
  await shot(anon, 'places');

  // Alice starts a lunch
  const alice = await signIn('alice@example.com');
  await alice.fill('input[name=title]', 'Browser test lunch');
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
  await alice.waitForFunction(() => document.querySelector('.people')?.textContent.includes('from Rand Tower'), null, { timeout: 8000 });
  ok('live update: alice sees bob start from Rand Tower');

  // Bob votes: render-on-write for Bob, SSE refetch for Alice
  const first = (await bob.textContent('.suggest li .s-main a')).trim();
  await bob.click('.suggest li:first-child button[hx-post="/rpc/lunch_vote"]');
  await bob.waitForSelector('.suggest li.mine');
  await alice.waitForFunction(name => [...document.querySelectorAll('.suggest li')]
    .some(li => li.textContent.includes(name) && li.textContent.includes('Bob')), first, { timeout: 8000 });
  ok('live update: alice sees bob vote for', first);

  // Toast from an HX-Trigger header
  await bob.fill('.invite input[name=email]', 'carol@example.com');
  await bob.click('.invite button');
  await bob.waitForSelector('.toast');
  ok('toast:', (await bob.textContent('.toast')).trim());

  // Alice picks; Bob sees the decision and his walk
  alice.once('dialog', d => d.accept());
  await alice.click(`.suggest li:has-text("${first}") button[hx-post="/rpc/lunch_decide"]`);
  await bob.waitForSelector('.decided', { timeout: 8000 });
  ok('live update: decided on', (await bob.textContent('.decided h2')).trim());
  await shot(alice, 'lunch');

  // Rate a place with the star input
  await bob.goto(`${BASE}/places/second-floor-pho`);
  await bob.click('label[for=rate-5]');
  await bob.fill('textarea[name=body]', 'Tested from a browser.');
  await bob.click('.review-form button[type=submit]');
  await bob.waitForSelector('text=Update review');
  ok('review saved');

  if (SHOTS) {
    for (const [path, name] of [['/', 'home'], ['/buildings', 'buildings'], ['/buildings/ids-center', 'building'],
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
