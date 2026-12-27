// node --test reset.test.mjs : the forgotten-PIN reset against a fake database.
import test from 'node:test';
import { registerHooks } from 'node:module';
import assert from 'node:assert/strict';

const calls = [];
let live = true, reply = { data: { ok: true, withdraw_hold_until: '2026-12-28T09:00:00Z' }, error: null };
// The service's two packages come from Lambda layers, so small stand-ins take their place here.
globalThis.fakeDb = { rpc: async (name, args) => { calls.push({ name, args }); return name === 'session_is_live' ? { data: live, error: null } : reply; }, schema: () => { throw new Error('a reset never reads or writes the PIN table itself'); } };
const fakes = {
  '@supabase/supabase-js': 'export const createClient = () => globalThis.fakeDb;',
  bcryptjs: 'export default { hash: async (pin) => `$2a$10$hash-of-${pin}`, compare: async () => false };',
};
registerHooks({ resolve: (name, context, next) => (fakes[name] ? { url: `data:text/javascript,${encodeURIComponent(fakes[name])}`, shortCircuit: true } : next(name, context)) });
const { handler } = await import('./index.mjs');

const send = async (body, who = { user_id: 'u1', session_id: 's1' }) => {
  calls.length = 0;
  const r = await handler({ httpMethod: 'POST', body: JSON.stringify(body), requestContext: { authorizer: who } });
  let said = r.body; try { said = JSON.parse(r.body); } catch { /* plain words */ }
  return { status: r.statusCode, said, headers: r.headers, asked: calls.find((c) => c.name === 'reset_login_pin') };
};

test('the person and the session come from the sign-in, the PIN is only ever sent scrambled', async () => {
  const r = await send({ reset: true, newPin: '730164', userId: 'someone else' });
  assert.equal(r.status, 200);
  assert.deepEqual(r.said, { success: true, withdraw_hold_until: '2026-12-28T09:00:00Z' });
  assert.deepEqual(r.asked.args, { p_user_id: 'u1', p_session_id: 's1', p_pin_hash: '$2a$10$hash-of-730164' });
  assert.equal(r.headers['Access-Control-Allow-Origin'], '*');
});
test('a weak or short PIN, or no session, never reaches the database', async () => {
  for (const [pin, code] of [['111111', 'PIN_WEAK'], ['123456', 'PIN_WEAK'], ['73016', 'PIN_FORMAT'], [undefined, 'PIN_FORMAT']]) {
    const r = await send({ reset: true, newPin: pin });
    assert.equal(r.status, 400); assert.equal(r.said.code, code); assert.equal(r.asked, undefined);
  }
  const none = await send({ reset: true, newPin: '730164' }, { user_id: 'u1' });
  assert.equal(none.status, 401); assert.equal(none.asked, undefined);
});
test('no fresh code, a failure and a signed-out session are each said', async () => {
  reply = { data: { ok: false, code: 'PIN_NEEDS_CODE' }, error: null };
  let r = await send({ reset: true, newPin: '730164' }); assert.equal(r.status, 403); assert.equal(r.said.code, 'PIN_NEEDS_CODE');
  reply = { data: null, error: { message: 'secret detail' } };
  r = await send({ reset: true, newPin: '730164' }); assert.equal(r.status, 500); assert.ok(!JSON.stringify(r.said).includes('secret'));
  live = false;
  r = await send({ reset: true, newPin: '730164' }); assert.equal(r.status, 401); assert.equal(r.said.code, 'AX_SESSION_REVOKED'); live = true;
});
test('only `reset: true` skips the old PIN', async () => {
  for (const reset of ['true', 1, undefined]) { const r = await send({ reset, newPin: '730164' }); assert.equal(r.status, 400); assert.equal(r.asked, undefined); }
});
