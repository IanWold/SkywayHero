// Screenshots of the main pages, at desktop and phone sizes, for checking how they look.
// Not a test: it saves the pictures to ./shots and checks nothing.
//
//   npm run shots                         # against https://localhost
//   BASE=http://localhost:8080 npm run shots
import { chromium } from '@playwright/test';
import { mkdirSync } from 'node:fs';

const BASE = process.env.BASE || 'https://localhost';
const PAGES = [
    ['/', 'home'],
    ['/places?category=restaurants', 'restaurants'],
    ['/places/second-floor-pho', 'place'],
    ['/buildings/ids-center', 'building'],
    ['/route?start=rand-tower&dest=city-hall', 'route'],
    ['/lunch', 'lunches'],
    ['/lunch/teamlunch', 'lunch'],
    ['/account', 'account'],
];
const SIZES = { desktop: { width: 1280, height: 900 }, phone: { width: 390, height: 844 } };

mkdirSync('shots', { recursive: true });
const browser = await chromium.launch();
try {
    for (const [size, viewport] of Object.entries(SIZES)) {
        const context = await browser.newContext({ baseURL: BASE, ignoreHTTPSErrors: true, viewport });
        const page = await context.newPage();
        // Bob, from the sample data, so the lunch pages have something in them.
        await page.goto('/login');
        await page.getByLabel('Username or email').fill('bob');
        await page.getByLabel('Password').fill('skyway-demo');
        await page.getByRole('button', { name: 'Sign in' }).click();
        await page.waitForURL('/');
        for (const [path, name] of PAGES) {
            await page.goto(path);
            await page.screenshot({ path: `shots/${name}-${size}.png`, fullPage: true });
        }
        await context.close();
    }
    console.log(`saved ${PAGES.length * Object.keys(SIZES).length} screenshots in shots/`);
} finally {
    await browser.close();
}
