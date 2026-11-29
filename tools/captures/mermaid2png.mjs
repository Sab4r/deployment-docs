// Render Mermaid diagrams to PNG (Playwright + mermaid from jsDelivr). Usage: node mermaid2png.mjs in.mmd out.png
import { chromium } from 'playwright';
import fs from 'node:fs';

const [src, out] = process.argv.slice(2);
const code = fs.readFileSync(src, 'utf8');
const html = `<!doctype html><html><head><meta charset="utf-8"><style>
body{margin:0;background:#fff;font-family:'Segoe UI',Arial,sans-serif}#d{display:inline-block;padding:24px}</style></head>
<body><div id="d"><pre class="mermaid">${code.replace(/</g, '&lt;')}</pre></div>
<script type="module">
import mermaid from 'https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs';
mermaid.initialize({ startOnLoad: false, theme: 'neutral', flowchart: { htmlLabels: true, curve: 'basis' },
  themeVariables: { fontFamily: 'Segoe UI, Arial', fontSize: '16px' } });
document.querySelector('.mermaid').textContent = ${JSON.stringify(code)};
await mermaid.run();
window.__done = true;
</script></body></html>`;
const browser = await chromium.launch();
const page = await browser.newPage({ deviceScaleFactor: 2, viewport: { width: 1800, height: 1200 } });
await page.setContent(html);
await page.waitForFunction(() => window.__done === true, null, { timeout: 60000 });
await page.locator('#d').screenshot({ path: out });
await browser.close();
console.log(`OK ${out}`);
