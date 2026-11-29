// Backup demo video (CDC §10): records the real tools with Playwright (1280x720) and writes the subtitle timeline.
// Usage: node demo-video.mjs <outDir>   -> <outDir>/raw.webm + <outDir>/demo.srt
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { loadSecrets, FORBIDDEN } from './common.mjs';

const OUT = process.argv[2];
const CAPS = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1')), '../../../wso2-apim-app/docs/captures');
const S = loadSecrets();
fs.mkdirSync(OUT, { recursive: true });

const browser = await chromium.launch();
const ctx = await browser.newContext({
    viewport: { width: 1280, height: 720 }, ignoreHTTPSErrors: true, locale: 'fr-FR', timezoneId: 'Africa/Tunis',
    recordVideo: { dir: OUT, size: { width: 1280, height: 720 } },
});
const page = await ctx.newPage();
const t0 = Date.now();
const cues = [];

async function sanitize() {
    await page.evaluate((src) => {
        const re = new RegExp(src, 'i');
        const mail = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+/;
        document.querySelectorAll('input[type=password],img.avatar,.avatar-user').forEach((e) => { e.style.filter = 'blur(6px)'; });
        const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        while (w.nextNode()) {
            const n = w.currentNode; const el = n.parentElement;
            if (!el) continue;
            if (re.test(n.textContent)) (el.closest('li, tr, p') || el).style.visibility = 'hidden';
            if (mail.test(n.textContent)) el.style.filter = 'blur(6px)';
        }
    }, FORBIDDEN.source).catch(() => {});
}

async function overlay(section) {
    await page.evaluate((sec) => {
        let b = document.getElementById('__demo_banner');
        if (!b) {
            b = document.createElement('div'); b.id = '__demo_banner';
            b.style.cssText = 'position:fixed;top:0;left:0;right:0;z-index:2147483647;background:rgba(31,56,100,.93);color:#fff;'
                + 'font:600 15px/34px Segoe UI,Arial;padding:0 14px;display:flex;justify-content:space-between';
            document.body.appendChild(b);
        }
        const now = new Intl.DateTimeFormat('fr-FR', { timeZone: 'Africa/Tunis', dateStyle: 'short', timeStyle: 'medium' }).format(new Date());
        b.innerHTML = `<span>${sec}</span><span>${now} (Tunis)</span>`;
    }, section).catch(() => {});
}

async function scene(section, subtitle, url, { seconds = 14, scroll = 0, before } = {}) {
    const start = (Date.now() - t0) / 1000;
    try {
        await page.goto(url, { waitUntil: 'load', timeout: 45000 });
    } catch { /* keep going */ }
    if (before) await before().catch(() => {});
    await page.waitForTimeout(2500);
    await sanitize();
    await overlay(section);
    const steps = Math.max(1, Math.floor(seconds / 2));
    for (let i = 0; i < steps; i++) {
        if (scroll) await page.mouse.wheel(0, scroll / steps);
        await page.waitForTimeout(1600);
        await sanitize();
        await overlay(section);
    }
    cues.push({ start, end: (Date.now() - t0) / 1000, text: subtitle });
}

const img = (f) => 'file:///' + path.join(CAPS, f).replace(/\\/g, '/');

// logins (one context = one video)
await page.goto('http://localhost:9000/login');
await page.fill('#j_username', 'admin');
await page.fill('input[name=j_password]', S.JENKINS_ADMIN_PASSWORD);
await Promise.all([page.waitForLoadState('load'), page.click('button[name=Submit], [type=submit]')]);
await ctx.request.post('http://localhost:9002/api/authentication/login', { form: { login: 'admin', password: S.SONAR_ADMIN_PASSWORD } });
const a = await ctx.request.post('https://argocd.wso2.com/api/v1/session', { data: { username: 'admin', password: S.ARGOCD_ADMIN_PASSWORD } });
const { token } = await a.json();
await ctx.addCookies([{ name: 'argocd.token', value: token, domain: 'argocd.wso2.com', path: '/', secure: true }]);
await ctx.request.post('https://grafana.wso2.com/login', { data: { user: 'admin', password: S.GRAFANA_ADMIN_PASSWORD } });
const t1 = Date.now();  // logins are cut out of the final video
cues.length = 0;

await scene('1. Gestion de versions', 'Chaque changement passe par une pull request ; les rulesets imposent le check Jenkins.',
    'https://github.com/Sab4r/wso2-apim-app/pulls?q=is%3Apr', { seconds: 10 });
await scene('2. Intégration continue', 'Le webhook déclenche Jenkins : tests, Sonar, sécurité, image, intégration, publication, GitOps.',
    'http://localhost:9000/job/wso2-apim-app/job/develop/', { seconds: 16, scroll: 700 });
await scene('2. Intégration continue', 'Release 0.6.0 (main #3) : vert de bout en bout, jusqu\'aux smoke tests post-déploiement.',
    'http://localhost:9000/job/wso2-apim-app/job/main/', { seconds: 12, scroll: 500 });
await scene('3. Test rouge bloquant', 'PR-6 #1 : une assertion cassée fait échouer Unit Tests ; toutes les étapes suivantes sont sautées.',
    'http://localhost:9000/job/wso2-apim-app/job/PR-6/', { seconds: 12 });
await scene('3. Test rouge bloquant', 'Sur GitHub, le check unit-tests est en échec : la fusion est impossible.',
    'https://github.com/Sab4r/wso2-apim-app/pull/6/checks', { seconds: 12 });
await scene('4. Qualité', 'SonarQube après corrections : notes A, couverture 67 %, Quality Gate « Passed » (bloquant).',
    'http://localhost:9002/dashboard?id=wso2-apim-app&codeScope=overall', { seconds: 12 });
await scene('5. Artéfacts', 'Nexus : zip Maven apim-customization, release 0.6.0 et snapshots.', img('10-nexus-snapshot-release.png'), { seconds: 9 });
await scene('5. Artéfacts', 'Docker Hub : image sab4r/wso2am-custom versionnée (snapshot + release 4.7.0_0.6.0).', img('11-dockerhub-tags.png'), { seconds: 9 });
await scene('6. Sécurité', 'Dependency-Check (PR-7 #1) et Trivy (PR-7 #2) ont bloqué : correction et exceptions datées.', img('12b-dc-trivy-blocked.png'), { seconds: 11 });
await scene('6. Sécurité', 'Rapport Trivy archivé par Jenkins pour chaque build.',
    'http://localhost:9000/job/wso2-apim-app/job/develop/lastSuccessfulBuild/Trivy_20image/', { seconds: 9, scroll: 600 });
await scene('7. Déploiement GitOps', 'Argo CD : application wso2 Synced et Healthy — WSO2 et MySQL (StatefulSet + PVC).',
    'https://argocd.wso2.com/applications/argocd/wso2?view=tree', { seconds: 14 });
await scene('7. Déploiement GitOps', 'Pods Running, smoke tests et persistance MySQL après suppression du pod.', img('15a-k8s-mysql-persistence.png'), { seconds: 11, scroll: 400 });
await scene('7. Déploiement GitOps', 'Rollback par git revert : l\'historique Argo CD revient à l\'image saine.', img('17b-rollback-after.png'), { seconds: 10 });
await scene('8. Application', 'DevPortal servi via Envoy Gateway (TLS), avec le footer de marque.',
    'https://am.wso2.com/devportal/apis', { seconds: 10, scroll: 1200 });
await scene('9. Supervision', 'Grafana : disponibilité WSO2 et MySQL, ressources des pods, redémarrages.',
    'https://grafana.wso2.com/d/wso2-apim?orgId=1&from=now-3h&to=now', { seconds: 14, scroll: 500 });
await scene('9. Supervision', 'Test : WSO2 à zéro réplica, l\'alerte WSO2APIMDown passe en FIRING, puis se résout.',
    img('20a-prometheus-alert-firing.png'), { seconds: 10 });

await page.close();
const video = await page.video().path();
await ctx.close();
await browser.close();
const offset = (t1 - t0) / 1000;
const fmt = (s) => { const ms = Math.max(0, Math.round(s * 1000)); const h = Math.floor(ms / 3600000); const m = Math.floor(ms / 60000) % 60;
    const ss = Math.floor(ms / 1000) % 60; return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(ss).padStart(2, '0')},${String(ms % 1000).padStart(3, '0')}`; };
const srt = cues.map((c, i) => `${i + 1}\n${fmt(c.start - offset)} --> ${fmt(c.end - offset)}\n${c.text}\n`).join('\n');
fs.writeFileSync(path.join(OUT, 'demo.srt'), srt, 'utf8');
fs.renameSync(video, path.join(OUT, 'raw.webm'));
fs.writeFileSync(path.join(OUT, 'offset.txt'), String(offset));
console.log('raw video + srt ok, offset', offset.toFixed(1), 's, scenes', cues.length);
