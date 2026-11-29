// One-time interactive login (captures, E.3): opens a visible Chromium on the GitHub (or Docker Hub)
// login page; the owner signs in HIMSELF; the session is saved to ~/.apim-secrets/playwright-<site>.json
// (storageState) and reused by capture.mjs. Credentials are never typed nor read by this script.
//   node login.mjs github | dockerhub
import { chromium } from 'playwright';
import os from 'node:os';
import path from 'node:path';
import fs from 'node:fs';

const SITES = {
    github: {
        url: 'https://github.com/login',
        done: async (ctx) => (await ctx.cookies('https://github.com')).some((c) => c.name === 'logged_in' && c.value === 'yes'),
    },
    dockerhub: {
        url: 'https://login.docker.com/u/login',
        done: async (ctx, page) => /hub\.docker\.com\/(repositories|u\/)/.test(page.url()),
    },
};

const site = process.argv[2] || 'github';
const cfg = SITES[site];
if (!cfg) {
    console.error(`unknown site ${site} (github|dockerhub)`);
    process.exit(2);
}
const dir = process.env.APIM_SECRETS_DIR || path.join(os.homedir(), '.apim-secrets');
const out = path.join(dir, `playwright-${site}.json`);

const browser = await chromium.launch({ headless: false });
const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
const page = await ctx.newPage();
await page.goto(cfg.url);
console.log(`Sign in to ${site} in the opened window (LOGIN_TIMEOUT_MIN, default 30 min)…`);

const deadline = Date.now() + Number(process.env.LOGIN_TIMEOUT_MIN || 30) * 60 * 1000;
while (Date.now() < deadline) {
    if (await cfg.done(ctx, page).catch(() => false)) break;
    await page.waitForTimeout(2000);
}
if (!(await cfg.done(ctx, page).catch(() => false))) {
    console.error('login not detected, nothing saved');
    await browser.close();
    process.exit(1);
}
await page.waitForTimeout(2000);
fs.mkdirSync(dir, { recursive: true });
await ctx.storageState({ path: out });
fs.chmodSync(out, 0o600);
console.log(`session saved to ${out}`);
await browser.close();
