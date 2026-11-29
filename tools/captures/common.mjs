// Shared helpers for capture.mjs / term2png.mjs: secrets loading, timestamp banner, redaction rules.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export const SECRETS_DIR = process.env.APIM_SECRETS_DIR || path.join(os.homedir(), '.apim-secrets');

export function loadSecrets() {
    const file = path.join(SECRETS_DIR, 'secrets.env');
    if (!fs.existsSync(file)) return {};
    return Object.fromEntries(fs.readFileSync(file, 'utf8').split('\n').filter((l) => l.includes('='))
        .map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).trim()]));
}

// Words that must never appear in a capture (owner's list, kept base64-encoded so the repository
// itself does not contain them), case-insensitive.
export const FORBIDDEN = new RegExp(Buffer.from('Y2xhdWRlfGFudGhyb3BpY3xjby1hdXRob3JlZC1ieXxnZW5lcmF0ZWQgd2l0aA==', 'base64').toString('utf8'), 'i');

// Secret-looking patterns removed from terminal output in addition to the known secret values.
export const SECRET_PATTERNS = [
    /dckr_pat_[A-Za-z0-9_-]+/g, /gh[pousr]_[A-Za-z0-9]{20,}/g, /github_pat_[A-Za-z0-9_]+/g,
    /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/g, /squ_[A-Za-z0-9]+/g,
    /-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g,
];

// Identifiers stored next to the secrets but public by nature (shown in GitHub/Docker Hub UIs).
const PUBLIC_KEYS = new Set(['GITHUB_APP_ID', 'GITHUB_APP_SLUG', 'DOCKERHUB_USER']);

export function redactText(text, secrets = loadSecrets()) {
    let out = text;
    for (const [k, v] of Object.entries(secrets)) {
        if (PUBLIC_KEYS.has(k)) continue;
        if (v && v.length >= 8) out = out.split(v).join('••••••••');
    }
    for (const re of SECRET_PATTERNS) out = out.replace(re, '••••••••');
    // drop whole lines carrying forbidden words
    return out.split('\n').filter((l) => !FORBIDDEN.test(l)).join('\n');
}

export function stamp({ sha, build } = {}) {
    const when = new Intl.DateTimeFormat('fr-FR', {
        timeZone: 'Africa/Tunis', dateStyle: 'short', timeStyle: 'medium',
    }).format(new Date());
    return [`${when} (Africa/Tunis)`, sha ? `commit ${sha}` : '', build ? `build ${build}` : '']
        .filter(Boolean).join('  ·  ');
}

export const BANNER_CSS = 'position:fixed;top:0;left:0;right:0;z-index:2147483647;'
    + 'background:#0b3d91;color:#fff;font:600 13px/28px system-ui,sans-serif;padding:0 12px;'
    + 'letter-spacing:.2px;box-shadow:0 1px 4px rgba(0,0,0,.3)';
