// Web captures with a timestamp banner (E.1). Usage: node capture.mjs steps.json
// steps.json: [{ "name": "02-jenkins-stages", "url": "...", "auth": "jenkins|sonar|nexus|argocd|grafana|none",
//               "waitFor": "css selector", "fullPage": false, "clip": "css selector", "sha": "...", "build": "...",
//               "blur": ["extra css selectors"], "hide": ["css selectors removed before capture"], "delayMs": 0 }]
// Output: ../../../wso2-apim-app/docs/captures/<name>.png (or OUT_DIR).
// Safety: secrets come from ~/.apim-secrets/secrets.env and are never written; password/token fields are blurred;
// every element whose text matches FORBIDDEN is hidden; the page is re-checked before the screenshot.
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadSecrets, stamp, BANNER_CSS, FORBIDDEN } from './common.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT_DIR = process.env.OUT_DIR || path.resolve(here, '../../../wso2-apim-app/docs/captures');
const S = loadSecrets();

const SENSITIVE = ['input[type=password]', 'input[name*=token i]', 'input[name*=secret i]', '[class*=token i] code',
    'input[type=email]', '.avatar-user', 'img.avatar', '[data-testid=github-avatar]'];

async function login(page, ctx, auth) {
    switch (auth) {
    case 'jenkins':
        await page.goto('http://localhost:9000/login');
        await page.fill('#j_username', 'admin');
        await page.fill('input[name=j_password]', S.JENKINS_ADMIN_PASSWORD);
        await Promise.all([page.waitForLoadState('networkidle'), page.click('button[name=Submit], [type=submit]')]);
        break;
    case 'sonar': {
        const r = await ctx.request.post('http://localhost:9002/api/authentication/login',
            { form: { login: 'admin', password: S.SONAR_ADMIN_PASSWORD } });
        if (!r.ok()) throw new Error(`sonar login ${r.status()}`);
        break;
    }
    case 'nexus':
        await page.goto('http://localhost:8082/');
        await page.click('#nx-header-signin-1145, a:has-text("Sign in"), button:has-text("Sign in")');
        await page.fill('input[name=username]', 'admin');
        await page.fill('input[name=password]', S.NEXUS_ADMIN_PASSWORD);
        await page.keyboard.press('Enter');
        await page.waitForTimeout(3000);
        break;
    case 'argocd': {
        const r = await ctx.request.post('https://argocd.wso2.com/api/v1/session',
            { data: { username: 'admin', password: S.ARGOCD_ADMIN_PASSWORD } });
        if (!r.ok()) throw new Error(`argocd login ${r.status()}`);
        const { token } = await r.json();
        await ctx.addCookies([{ name: 'argocd.token', value: token, domain: 'argocd.wso2.com', path: '/', secure: true }]);
        break;
    }
    case 'grafana': {
        const r = await ctx.request.post('https://grafana.wso2.com/login',
            { data: { user: 'admin', password: S.GRAFANA_ADMIN_PASSWORD } });
        if (!r.ok()) throw new Error(`grafana login ${r.status()}`);
        break;
    }
    default:
        break;
    }
}

async function sanitize(page, step) {
    await page.evaluate(({ sensitive, extraBlur, hide, forbidden }) => {
        const re = new RegExp(forbidden, 'i');
        for (const sel of hide || []) document.querySelectorAll(sel).forEach((e) => e.remove());
        for (const sel of [...sensitive, ...(extraBlur || [])]) {
            document.querySelectorAll(sel).forEach((e) => { e.style.filter = 'blur(6px)'; });
        }
        // Hide the smallest elements whose own text matches a forbidden word.
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        const hits = new Set();
        while (walker.nextNode()) {
            const n = walker.currentNode;
            if (re.test(n.textContent)) hits.add(n.parentElement);
        }
        document.querySelectorAll('[title],[alt],[aria-label]').forEach((e) => {
            if (re.test(e.getAttribute('title') || '') || re.test(e.getAttribute('alt') || '')
                || re.test(e.getAttribute('aria-label') || '')) hits.add(e);
        });
        for (const e of hits) {
            const row = e.closest('li, tr, .TimelineItem, .commit, [role=row], p') || e;
            row.style.visibility = 'hidden';
        }
        // Blur any text that looks like an e-mail address (commit authors, profiles...)
        const mail = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+/;
        const w2 = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        while (w2.nextNode()) {
            const n = w2.currentNode;
            if (mail.test(n.textContent) && n.parentElement) n.parentElement.style.filter = 'blur(6px)';
        }
        window.__hiddenForbidden = hits.size;
    }, { sensitive: SENSITIVE, extraBlur: step.blur, hide: step.hide, forbidden: FORBIDDEN.source });
}

async function stillForbidden(page) {
    return page.evaluate((src) => {
        const re = new RegExp(src, 'i');
        const visible = (e) => {
            for (let x = e; x; x = x.parentElement) {
                const cs = getComputedStyle(x);
                if (cs.visibility === 'hidden' || cs.display === 'none') return false;
            }
            return true;
        };
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            const n = walker.currentNode;
            if (re.test(n.textContent) && visible(n.parentElement)) return n.textContent.trim().slice(0, 60);
        }
        return null;
    }, FORBIDDEN.source);
}

const steps = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
fs.mkdirSync(OUT_DIR, { recursive: true });
const browser = await chromium.launch();
const results = [];
for (const step of steps) {
    const ctx = await browser.newContext({
        viewport: { width: 1600, height: 1000 }, deviceScaleFactor: 1.5, colorScheme: 'light',
        ignoreHTTPSErrors: true, locale: 'fr-FR', timezoneId: 'Africa/Tunis',
    });
    const page = await ctx.newPage();
    try {
        await login(page, ctx, step.auth || 'none');
        await page.goto(step.url, { waitUntil: step.waitUntil || 'load', timeout: 60000 });
        if (step.waitFor) await page.waitForSelector(step.waitFor, { timeout: 30000 });
        if (step.delayMs) await page.waitForTimeout(step.delayMs);
        await sanitize(page, step);
        const left = await stillForbidden(page);
        if (left) throw new Error(`forbidden text still visible: "${left}"`);
        await page.evaluate(({ text, css }) => {
            const b = document.createElement('div');
            b.id = '__capture_banner'; b.textContent = text; b.style.cssText = css;
            document.body.appendChild(b);
            document.body.style.paddingTop = `${(parseInt(getComputedStyle(document.body).paddingTop, 10) || 0) + 28}px`;
        }, { text: `${stamp(step)}  ·  ${step.url.replace(/\?.*$/, '')}`, css: BANNER_CSS });
        const file = path.join(OUT_DIR, `${step.name}.png`);
        if (step.clip) {
            await page.locator(step.clip).first().screenshot({ path: file });
        } else {
            await page.screenshot({ path: file, fullPage: !!step.fullPage });
        }
        results.push({ name: step.name, file, ok: true });
        console.log(`OK  ${step.name}`);
    } catch (e) {
        results.push({ name: step.name, ok: false, error: e.message });
        console.log(`ERR ${step.name}: ${e.message}`);
    }
    await ctx.close();
}
await browser.close();
fs.writeFileSync(path.join(OUT_DIR, '.last-run.json'), JSON.stringify(results, null, 2));
process.exit(results.every((r) => r.ok) ? 0 : 1);
