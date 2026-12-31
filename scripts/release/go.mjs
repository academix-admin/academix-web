// A release, in the only order that is safe:  npm run release
//   1. What is on `main` is built by Vercel, which runs release:check first. A failing check: nothing is built, nothing changes.
//   2. The new version is walked at its own address, while people still have the old one.
//   3. It becomes the website, and is walked once more there. If that fails, the version before comes back by itself.
// Needs Vercel's "Auto-assign Custom Production Domains" off for step 2 to mean anything; it says so, and stops, if it is on.
//   npm run release -- --look      says what it would do, and changes nothing
import { execFileSync } from 'node:child_process';
import { settings, walk } from './walk.mjs';

const env = settings(), look = process.argv.includes('--look'), SITE = 'https://www.academix4u.com';
const api = async (path, method = 'GET') => { const r = await fetch(`https://api.vercel.com${path}${path.includes('?') ? '&' : '?'}teamId=${TEAM}`, { method, headers: { Authorization: `Bearer ${env.VERCEL_TOKEN}` } }); const j = await r.json().catch(() => ({})); if (!r.ok) throw new Error(`Vercel ${r.status} ${path.split('?')[0]}: ${j.error?.message ?? ''}`); return j; };
const TEAM = 'team_YO6fuKqJ671dhEF0d4EreR4Z', NAME = 'academix-web';
const stop = (why) => { console.log(`\nSTOPPED: ${why}`); process.exit(1); };
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (what, ms, ask) => { const end = Date.now() + ms; for (;;) { const x = await ask(); if (x) return x; if (Date.now() > end) stop(`${what} took too long`); await wait(10_000); } };

const sha = execFileSync('git', ['ls-remote', 'https://academix-admin@github.com/academix-admin/academix-web.git', 'refs/heads/main'], { encoding: 'utf8', env: { ...process.env, GIT_TERMINAL_PROMPT: '0' } }).slice(0, 40);
// What people have is what the real address serves: a project's "production" can already be a build nobody has been given.
const served = () => api(`/v13/deployments/${new URL(SITE).host}`);
const project = await api(`/v9/projects/${NAME}`), before = await served();
console.log(`On main: ${sha.slice(0, 8)}. People have: ${before?.meta?.githubCommitSha?.slice(0, 8)}.`);
if (before?.meta?.githubCommitSha === sha) { console.log('Already live. Walking it.'); process.exit((await walk(SITE, env)) ? 0 : 1); }
if (project.autoAssignCustomDomains !== false) stop('Vercel still gives every new build to people at once. Turn off "Auto-assign Custom Production Domains" first.');

const next = await until('The build', 25 * 6e4, async () => {
  const d = (await api(`/v6/deployments?projectId=${project.id}&target=production&limit=10`)).deployments.find((x) => x.meta?.githubCommitSha === sha), state = d?.readyState ?? d?.state;
  if (['ERROR', 'CANCELED', 'BLOCKED'].includes(state)) stop(`the build says ${state}. People still have the version before. The reason is in Vercel, or in: npm run release:check`);
  return state === 'READY' ? d : null;
});
console.log(`Built: https://${next.url}. Walking it before anybody has it.`);
if (!(await walk(`https://${next.url}`, env))) stop('the new version does not walk. People still have the version before.');
if (look) { console.log('\nIt would go live now.'); process.exit(0); }

await api(`/v10/projects/${project.id}/promote/${next.uid}`, 'POST');
await until('Going live', 3 * 6e4, async () => (await served()).id === next.uid);
console.log('Live. Walking it where people are.');
if (await walk(SITE, env)) { console.log(`\nReleased ${sha.slice(0, 8)}.`); process.exit(0); }
await api(`/v1/projects/${project.id}/rollback/${before.id}`, 'POST');
stop(`it did not walk once live, so ${before.meta?.githubCommitSha?.slice(0, 8)} was put back.`);
