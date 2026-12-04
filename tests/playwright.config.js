// The tests run against the stack that's already up (docker compose up -d --build --wait),
// with the sample data (SEED=true, the default):
//
//   npm test                          # everything, against https://localhost
//   npx playwright test lunch         # the files whose names match
//   npx playwright test --no-deps     # skip the crawl (pages.spec.js) that runs first
//   BASE=http://localhost:8080 npm test  # another address
//
// A failed test keeps a trace: npx playwright show-trace test-results/<test>/trace.zip
import { defineConfig } from '@playwright/test';

export default defineConfig({
    timeout: 60_000,
    // Live updates arrive in well under a second, and the outbox sends email every 10 s.
    expect: { timeout: 10_000 },
    forbidOnly: !!process.env.CI,
    workers: process.env.CI ? 2 : undefined,
    reporter: process.env.CI ? [['list'], ['html', { open: 'never' }]] : [['list']],
    use: {
        baseURL: process.env.BASE || 'https://localhost',
        ignoreHTTPSErrors: true,  // Caddy's local certificate authority
        trace: 'retain-on-failure',
    },
    projects: [
        // The crawl goes first, on its own: other tests add and close places it would visit.
        { name: 'pages', testMatch: 'pages.spec.js' },
        { name: 'flows', testIgnore: 'pages.spec.js', dependencies: ['pages'] },
    ],
});
