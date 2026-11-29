// Terminal-output captures (E.1). Usage:
//   node term2png.mjs <name> "<command>" [--display "<command shown>"] [--sha <sha>] [--build <n>] [--cwd <dir>]
// Runs the command with bash, removes secret values / secret-looking strings and every line containing a
// forbidden word, renders ANSI colours in a dark terminal page (prompt PS C:\Users\ayami>) with the timestamp
// banner, and saves ../../../wso2-apim-app/docs/captures/<name>.png (or OUT_DIR).
import { chromium } from 'playwright';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import Convert from 'ansi-to-html';
import { redactText, stamp, BANNER_CSS, FORBIDDEN } from './common.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT_DIR = process.env.OUT_DIR || path.resolve(here, '../../../wso2-apim-app/docs/captures');

const [name, command, ...rest] = process.argv.slice(2);
if (!name || !command) {
    console.error('usage: node term2png.mjs <name> "<command>" [--display ...] [--sha ...] [--build ...] [--cwd ...]');
    process.exit(2);
}
const opt = {};
for (let i = 0; i < rest.length; i += 2) opt[rest[i].replace(/^--/, '')] = rest[i + 1];

const run = spawnSync('bash', ['-lc', command], {
    cwd: opt.cwd || process.cwd(), encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '1', CLICOLOR_FORCE: '1', TERM: 'xterm-256color' },
});
const raw = `${run.stdout || ''}${run.stderr || ''}`.replace(/\r/g, '');
const clean = redactText(raw);
const shown = redactText(opt.display || command);
if (FORBIDDEN.test(clean) || FORBIDDEN.test(shown)) throw new Error('forbidden word survived the filter');

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const body = new Convert({ fg: '#d4d4d4', bg: '#1e1e1e', escapeXML: true }).toHtml(clean);
const html = `<!doctype html><html><head><meta charset="utf-8"><style>
body{margin:0;background:#1e1e1e;color:#d4d4d4;font:13px/1.45 Consolas,'Cascadia Mono',monospace}
#t{padding:40px 18px 18px;white-space:pre-wrap;word-break:break-all}
.p{color:#4ec9b0}.c{color:#dcdcaa}</style></head><body>
<div style="${BANNER_CSS}">${esc(stamp(opt))}  ·  terminal</div>
<div id="t"><span class="p">PS C:\\Users\\ayami&gt;</span> <span class="c">${esc(shown)}</span>
${body}</div></body></html>`;

fs.mkdirSync(OUT_DIR, { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1400, height: 400 }, deviceScaleFactor: 1.5 });
await page.setContent(html);
const file = path.join(OUT_DIR, `${name}.png`);
await page.locator('body').screenshot({ path: file });
await browser.close();
console.log(`OK  ${name} (exit ${run.status})`);
