// A person's first minutes on a new version, before people get it: the pages open to all, signing in, all five tabs, and the PIN lock with
// the PIN service's own answers played back (31 Dec 2026: one of them was misread, and nobody could get in). It saves, pays and joins nothing.
//   node scripts/release/walk.mjs https://www.academix4u.com
import { mkdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { chromium } from '@playwright/test';

export function settings(root = process.cwd()) {
  return Object.fromEntries(readFileSync(join(root, '.env.local'), 'utf8').split(/\r?\n/).map((l) => l.match(/^([A-Z0-9_]+)=(.*)$/)).filter(Boolean).map((m) => [m[1], m[2].trim().replace(/^["']|["']$/g, '')]));
}
const OPEN = ['/', '/play', '/try/quiz', '/story', '/games', '/practise', '/tonight', '/rules', '/help', '/signup'];
/** Never let through, whoever presses what: they move money, take a seat, or write under a name. */
const NEVER = /\/rpc\/(join_|submit_|create_|update_|cancel_|gift_|advert_|treasury_|ad_account_|role_|delete_|post_)|make_payment|withdraw|\/pin\/(set|reset|change)/;
const LOCK = { wrong: [401, { success: false, attempts_left: 4, locked_until: null }], locked: [403, { success: false, message: 'x', locked_until: new Date(Date.now() + 14 * 6e4).toISOString() }], right: [200, { success: true }] };

export async function walk(base, env = settings()) {
  const shots = join(tmpdir(), 'academix-walk'); mkdirSync(shots, { recursive: true });
  // Some Nigerian networks cannot reach the server behind *.vercel.app. The site's own server answers for the same builds.
  const b = await chromium.launch({ channel: process.env.WALK_BROWSER ?? 'msedge', args: ['--host-resolver-rules=MAP *.vercel.app www.academix4u.com'] }), out = [], say = (ok, t) => { out.push({ ok, t }); console.log(ok ? 'ok  ' : 'FAIL', t); };
  const page = async () => {
    const c = await b.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true }), p = await c.newPage(), wrong = [];
    p.on('pageerror', (e) => wrong.push(String(e).slice(0, 200)));
    p.on('response', async (r) => { const u = r.url(); if (r.status() < 400 || [401, 423].includes(r.status()) || !/supabase\.co|amazonaws\.com|\/api\/|_next/.test(u)) return; const t = await r.text().catch(() => ''); if (!/AX_[A-Z]+|P0001/.test(t)) wrong.push(`${r.status()} ${new URL(u).pathname} ${t.slice(0, 120)}`); });
    await c.route('**/rpc/report_client_error', (r) => r.fulfill({ status: 204, body: '' }));
    await c.route(NEVER, (r) => (r.request().method() === 'OPTIONS' ? r.continue() : r.abort()));
    return { p, c, wrong };
  };
  /** Words on the page, and none of them the error page's. */
  const stands = async (p) => { for (let i = 0; i < 40; i++) { const t = (await p.evaluate(() => document.body.innerText).catch(() => '')).trim(); if (/Something went wrong|Une erreur est survenue|Application error/i.test(t)) return false; if (t.length > 60 && !(await p.locator('[aria-busy=true]:visible').count().catch(() => 0))) return true; await p.waitForTimeout(500); } return false; };
  const visitor = async (path) => { const { p, c, wrong } = await page(); try { const r = await p.goto(base + path, { waitUntil: 'load', timeout: 45000 }); const ok = await stands(p); await p.waitForTimeout(800); say(r.status() < 400 && ok && !wrong.length, `${path} ${wrong.join(' | ')}`); if (!ok || wrong.length) await p.screenshot({ path: join(shots, `open${path.replaceAll('/', '-')}.png`) }); } catch (e) { say(false, `${path} ${String(e).slice(0, 160)}`); } await c.close(); };
  const member = async () => {
    const { p, c, wrong } = await page(); let answer = 'wrong', asked = 0;
    await c.route('**/pin/verify', async (r) => { const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' }; if (r.request().method() === 'OPTIONS') return r.fulfill({ status: 200, headers: cors, body: '' }); asked++; const [status, json] = LOCK[answer]; return r.fulfill({ status, json, headers: cors }); });
    try {
      await p.goto(base + '/login', { waitUntil: 'load', timeout: 45000 }); const who = p.locator('input').first(); await who.waitFor(); await p.waitForTimeout(1500);
      await who.fill(env.TEST_USERNAME); const pass = p.locator('input[type=password]').first(); await pass.fill(env.TEST_PASSWORD); await pass.press('Enter');
      await p.waitForURL('**/main**', { timeout: 45000 }); say(true, 'signs in');
      const named = (tab) => p.locator('.ax-shell').getByText(new RegExp(`^${tab}$`, 'i')).filter({ visible: true }).last(); await named('Home').waitFor({ timeout: 30000 });
      for (const tab of ['Reward', 'Quiz', 'Payment', 'Profile', 'Home']) {
        const from = wrong.length; await named(tab).click({ timeout: 15000 }).catch((e) => wrong.push('no tab: ' + String(e).split('\n')[0]));
        const ok = await stands(p); await p.waitForTimeout(1200); await p.screenshot({ path: join(shots, `tab-${tab}.png`) }); say(ok && wrong.length === from, `tab ${tab} ${wrong.slice(from).join(' | ')}`);
      }
      const lock = p.locator('[role=dialog][aria-label="App locked"]'), type = async () => { for (const d of '135790') await lock.getByRole('button', { name: d, exact: true }).click(); await p.waitForTimeout(1500); return (await lock.locator('[aria-live=polite]').innerText().catch(() => '')).trim(); };
      await p.evaluate(() => window.dispatchEvent(new CustomEvent('ax:app-locked', { detail: { accountExists: true } }))); await lock.waitFor({ timeout: 10000 });
      let said = await type(); say(asked === 1 && /4/.test(said), `a wrong PIN is sent once and says what is left: "${said}"`);
      answer = 'locked'; asked = 0; said = await type(); say(asked === 1 && /\d:\d\d/.test(said), `a locked PIN says how long: "${said}"`);
      answer = 'right'; await type(); say(await lock.waitFor({ state: 'detached', timeout: 10000 }).then(() => true, () => false), 'the right PIN opens');
    } catch (e) { say(false, `signed in: ${String(e).slice(0, 200)}`); await p.screenshot({ path: join(shots, 'member.png') }).catch(() => {}); }
    await p.evaluate(async ([u, k]) => { const n = Object.keys(localStorage).find((x) => /^sb-.*-auth-token$/.test(x)); if (n) await fetch(u + '/auth/v1/logout?scope=local', { method: 'POST', headers: { apikey: k, Authorization: 'Bearer ' + JSON.parse(localStorage.getItem(n)).access_token } }); }, [env.NEXT_PUBLIC_SUPABASE_URL, env.NEXT_PUBLIC_SUPABASE_ANON_KEY]).catch(() => {});
    await c.close();
  };
  try { const open = [...OPEN], lane = async () => { while (open.length) await visitor(open.shift()); }; await Promise.all([member(), lane(), lane(), lane()]); } finally { await b.close(); }
  const bad = out.filter((x) => !x.ok).length; console.log(bad ? `${bad} failed. Pictures: ${shots}` : `ALL OK (${out.length})`);
  return bad === 0;
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('release/walk.mjs')) process.exit((await walk(process.argv[2].replace(/\/$/, ''))) ? 0 : 1);
