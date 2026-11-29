// Build docs/captures/preuves.pdf from INDEX.md: one capture per page with its caption (backup for the defence).
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';

const dir = process.argv[2];
const rows = fs.readFileSync(path.join(dir, 'INDEX.md'), 'utf8').split('\n')
    .filter((l) => /^\| \d/.test(l))
    .map((l) => l.split('|').map((c) => c.trim()))
    .map((c) => ({ id: c[1], file: (c[2].match(/\(([^)]+\.png)\)/) || [])[1], when: c[3], req: c[4], what: c[5], section: c[6] }))
    .filter((r) => r.file && fs.existsSync(path.join(dir, r.file)));
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/`/g, '');
const pages = rows.map((r) => {
    const b64 = fs.readFileSync(path.join(dir, r.file)).toString('base64');
    return `<section><h2>Capture ${esc(r.id)} — ${esc(r.req)}</h2><img src="data:image/png;base64,${b64}">
<p><b>${esc(r.what)}</b><br>${esc(r.when)} (Africa/Tunis) · ${esc(r.section)} · <code>${esc(r.file)}</code></p></section>`;
}).join('\n');
const html = `<!doctype html><html><head><meta charset="utf-8"><style>
@page{size:A4 landscape;margin:12mm}body{font:11pt 'Segoe UI',Arial;color:#222}
section{page-break-after:always;display:flex;flex-direction:column;height:180mm}
h2{color:#1F3864;font-size:15pt;margin:0 0 6px}img{max-width:100%;max-height:150mm;object-fit:contain;border:1px solid #ccc;align-self:center}
p{margin-top:8px;font-size:10pt}.cover{justify-content:center;text-align:center}</style></head><body>
<section class="cover"><h1 style="color:#1F3864">Preuves horodatées — chaîne CI/CD GitOps WSO2 APIM</h1>
<p>Tag de référence 0.6.0 (commit 4840f02be) · ${rows.length} captures · détail : docs/captures/INDEX.md et docs/PREUVES.md</p></section>
${pages}</body></html>`;
const browser = await chromium.launch();
const page = await browser.newPage();
await page.setContent(html, { waitUntil: 'load' });
await page.pdf({ path: path.join(dir, 'preuves.pdf'), format: 'A4', landscape: true, printBackground: true,
    displayHeaderFooter: true, headerTemplate: '<span></span>',
    footerTemplate: '<div style="font-size:8px;width:100%;text-align:center;color:#666">Preuves — page <span class="pageNumber"></span> / <span class="totalPages"></span></div>',
    margin: { top: '12mm', bottom: '14mm', left: '12mm', right: '12mm' } });
await browser.close();
console.log('preuves.pdf ok,', rows.length, 'captures');
