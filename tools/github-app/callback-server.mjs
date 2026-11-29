// GitHub App manifest flow, fully local (setup C1.6).
//   node tools/github-app/callback-server.mjs   → open http://localhost:9011/
// 1. "/" posts the manifest to GitHub (owner clicks "Create GitHub App").
// 2. GitHub redirects to /callback?code=… ; the code is exchanged (unauthenticated endpoint),
//    the private key is written to ~/.apim-secrets (PEM + PKCS#8 for Jenkins), never printed.
// 3. The browser is redirected to the installation page of the new App (owner clicks "Install").
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';

const PORT = 9011;
const SECRETS = process.env.APIM_SECRETS_DIR || path.join(os.homedir(), '.apim-secrets');
const STATE = crypto.randomBytes(16).toString('hex');

const manifest = {
    name: 'apim-gitops-jenkins-sab4r',
    url: 'https://github.com/Sab4r/wso2-apim-app',
    description: 'Jenkins CI for the apim-gitops project (checks, PR status, GitOps push).',
    redirect_url: `http://localhost:${PORT}/callback`,
    hook_attributes: { url: 'https://smee.io/apim-gitops-unused', active: false },
    public: false,
    default_permissions: {
        contents: 'write',
        checks: 'write',
        pull_requests: 'write',
        statuses: 'write',
        metadata: 'read',
        repository_hooks: 'write',
        administration: 'read',
    },
    default_events: ['push', 'pull_request'],
};

const esc = (s) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');

const page = `<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>GitHub App Jenkins</title>
<style>body{font:16px/1.5 system-ui,sans-serif;max-width:44rem;margin:3rem auto;padding:0 1rem}
button{font-size:1.1rem;padding:.7rem 1.4rem;background:#1f883d;color:#fff;border:0;border-radius:6px;cursor:pointer}
pre{background:#f6f8fa;padding:1rem;font-size:13px;overflow:auto}</style></head><body>
<h1>GitHub App Jenkins (apim-gitops)</h1>
<p>1. Cliquez le bouton, puis <b>Create GitHub App for Sab4r</b> sur GitHub.<br>
2. Vous serez renvoyé ici, puis automatiquement sur la page <b>Install</b> : choisissez
<i>Only select repositories</i> → wso2-apim-app, wso2-apim-helm, ci-app-pipelines, deployment-docs → <b>Install</b>.</p>
<form action="https://github.com/settings/apps/new?state=${STATE}" method="post">
<input type="hidden" name="manifest" value="${esc(JSON.stringify(manifest))}">
<button type="submit">Créer la GitHub App sur GitHub</button></form>
<h2>Manifest envoyé</h2><pre>${esc(JSON.stringify(manifest, null, 2))}</pre></body></html>`;

function appendEnv(name, value) {
    const file = path.join(SECRETS, 'secrets.env');
    const lines = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').split('\n').filter((l) => l && !l.startsWith(`${name}=`)) : [];
    lines.push(`${name}=${value}`);
    fs.writeFileSync(file, `${lines.join('\n')}\n`, { mode: 0o600 });
}

const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, `http://localhost:${PORT}`);
    if (url.pathname === '/') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(page);
        return;
    }
    if (url.pathname !== '/callback') {
        res.writeHead(404).end();
        return;
    }
    const code = url.searchParams.get('code');
    if (!code || url.searchParams.get('state') !== STATE) {
        res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8' }).end('code ou state invalide');
        return;
    }
    try {
        const r = await fetch(`https://api.github.com/app-manifests/${encodeURIComponent(code)}/conversions`, {
            method: 'POST',
            headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'apim-gitops-setup' },
        });
        if (!r.ok) throw new Error(`conversion HTTP ${r.status}`);
        const app = await r.json();
        fs.mkdirSync(SECRETS, { recursive: true });
        const pemFile = path.join(SECRETS, 'github-app-jenkins.pem');
        fs.writeFileSync(pemFile, app.pem, { mode: 0o600 });
        const pkcs8 = crypto.createPrivateKey(app.pem).export({ type: 'pkcs8', format: 'pem' });
        fs.writeFileSync(path.join(SECRETS, 'github-app-jenkins.pkcs8.pem'), pkcs8, { mode: 0o600 });
        if (app.webhook_secret) {
            fs.writeFileSync(path.join(SECRETS, 'github-app-webhook-secret'), app.webhook_secret, { mode: 0o600 });
        }
        appendEnv('GITHUB_APP_ID', String(app.id));
        appendEnv('GITHUB_APP_SLUG', app.slug);
        console.log(`GitHub App created: ${app.slug} (id ${app.id}); key stored in ${SECRETS}`);
        res.writeHead(302, { Location: `https://github.com/apps/${app.slug}/installations/new` }).end();
        setTimeout(() => server.close(), 2000);
    } catch (e) {
        console.error(`exchange failed: ${e.message}`);
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' }).end(`Échec de l'échange : ${e.message}`);
    }
});

server.listen(PORT, '127.0.0.1', () => console.log(`open http://localhost:${PORT}/`));
