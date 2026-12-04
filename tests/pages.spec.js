// Every page loads: the crawl starts at the home page and follows every link on this site,
// signed out and then as Alice (an admin), and fails on any page that doesn't answer 200.
// It needs no list of pages, so it keeps up with the app by itself, and it reads whatever
// data is there, so CI also runs it on the database it upgrades from the base branch.
import { test, expect, PASSWORD } from './fixtures.js';

// Visit every page reachable from `start`, a few at a time; return the ones that failed.
async function crawl(request, start = '/') {
    const seen = new Set([start]), queue = [start], failed = [];
    while (queue.length) {
        await Promise.all(queue.splice(0, 8).map(async path => {
            const res = await request.get(path);
            if (res.status() !== 200) {
                failed.push(`${path}: ${res.status()}`);
                return;
            }
            if (!res.headers()['content-type']?.startsWith('text/html')) return;
            for (const [, href] of (await res.text()).matchAll(/href="([^"]*)"/g)) {
                const url = new URL(href.replaceAll('&amp;', '&'), 'https://site');
                if (url.host !== 'site' || url.pathname.startsWith('/static/')) continue;
                const page = url.pathname + url.search;
                if (!seen.has(page)) {
                    seen.add(page);
                    queue.push(page);
                }
            }
        }));
    }
    return { visited: seen.size, failed };
}

test('every page loads, signed out', async ({ request }) => {
    const { visited, failed } = await crawl(request);
    expect(failed, `of ${visited} pages`).toEqual([]);
    expect(visited).toBeGreaterThan(20);
});

test('every page loads, signed in as an admin', async ({ request }) => {
    const login = await request.post('/rpc/login', {
        headers: { 'HX-Request': 'true' },
        form: { username_or_email: 'alice', password: PASSWORD, next: '/' },
    });
    expect(login.headers()['hx-redirect'], 'signed in').toBe('/');
    const { visited, failed } = await crawl(request);
    expect(failed, `of ${visited} pages`).toEqual([]);
    expect(visited).toBeGreaterThan(20);
});
