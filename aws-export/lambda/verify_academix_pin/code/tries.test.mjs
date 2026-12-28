// node --test tries.test.mjs : many PINs sent at once against a fake database that counts like pin_take_try (_pin_02).
import test from 'node:test';
import { registerHooks } from 'node:module';
import assert from 'node:assert/strict';

let row, looked;
const take = () => {
  if (!row) return { state: 'none' };
  if (row.locked) return { state: 'locked', locked_until: 'later' };
  if (!row.hash) return { state: 'unset' };
  row.tries++; if (row.tries >= 5) row.locked = true;
  return { state: 'go', pin_hash: row.hash, left: Math.max(0, 5 - row.tries), locked_until: row.locked ? 'later' : null };
};
const calls = [];
globalThis.fakeDb = { rpc: async (name) => { calls.push(name); if (name === 'pin_take_try') return { data: take(), error: null }; if (name === 'pin_try_right') { row.tries = 0; row.locked = false; } return { data: name === 'session_is_live' ? true : null, error: null }; }, schema: () => { throw new Error('the PIN table is never read or written here'); } };
globalThis.compared = async (pin, hash) => { looked++; await new Promise((r) => setTimeout(r, 5)); return hash === `hash-${pin}`; };
const fakes = { '@supabase/supabase-js': 'export const createClient = () => globalThis.fakeDb;', bcryptjs: 'export default { compare: (a, b) => globalThis.compared(a, b) };', 'node-fetch': 'export default null;' };
registerHooks({ resolve: (name, context, next) => (fakes[name] ? { url: `data:text/javascript,${encodeURIComponent(fakes[name])}`, shortCircuit: true } : next(name, context)) });
const { handler } = await import('./index.mjs');
const send = async (pin) => { const r = await handler({ httpMethod: 'POST', body: JSON.stringify({ pin }), requestContext: { authorizer: { user_id: 'u1', session_id: 's1' } } }); return { status: r.statusCode, ...JSON.parse(r.body) }; };

test('forty wrong PINs at once: five are looked at, the rest are refused', async () => {
  row = { hash: 'hash-730164', tries: 0 }; looked = 0;
  const said = await Promise.all(Array.from({ length: 40 }, (_, i) => send(String(100000 + i))));
  assert.equal(looked, 5); assert.equal(said.filter((r) => r.status === 401).length, 5); assert.equal(said.filter((r) => r.status === 403).length, 35);
});
test('the right PIN opens and clears the count; after the limit even the right one waits', async () => {
  row = { hash: 'hash-730164', tries: 3 };
  assert.deepEqual(await send('730164'), { status: 200, success: true }); assert.equal(row.tries, 0); assert.ok(calls.includes('session_unlock'));
  row = { hash: 'hash-730164', tries: 5, locked: true }; looked = 0;
  assert.equal((await send('730164')).status, 403); assert.equal(looked, 0);
});
test('no PIN set, and no record: the same answers as before', async () => {
  row = { hash: '' }; const a = await send('1'); assert.equal(a.status, 500); assert.equal(a.not_set, true);
  row = null; assert.equal((await send('1')).status, 404);
});
