// node --test aws-export/lambda/create_supabase_users/code/tickets.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { forPerson, isTooMany, mayTell, personAddress, takeTicket, waitAnswer } from './signup-core.mjs';

const T = '3f1c9a52-8f0e-4a37-9f43-0b6a1c2d3e4f';
const db = (answer) => ({ asked: [], async rpc(name, args) { this.asked.push([name, args]); return answer; } });

test('a good ticket is used up once, in the database', async () => {
  const d = db({ data: true, error: null });
  assert.equal(await takeTicket(d, T), true);
  assert.deepEqual(d.asked, [['sign_up_take', { p_ticket: T }]]);
  assert.equal(await takeTicket(db({ data: false, error: null }), T), false);
});

test('no ticket or a made-up one never reaches the database', async () => {
  const d = db({ data: true, error: null });
  for (const t of [undefined, null, '', 'yes', { a: 1 }]) assert.equal(await takeTicket(d, t), false);
  assert.equal(d.asked.length, 0);
});

test('a database error is not a yes', async () => {
  await assert.rejects(takeTicket(db({ data: null, error: new Error('down') }), T));
  assert.equal(await mayTell(db({ data: null, error: new Error('down') }), 'a@b.c'), false);
  assert.equal(await mayTell(db({ data: true, error: null }), 'a@b.c'), true);
});

test('the answer without a ticket', () => {
  const a = waitAnswer();
  assert.deepEqual([a.statusCode, JSON.parse(a.body).success, JSON.parse(a.body).code], [429, false, 'SIGNUP_WAIT']);
});

test('too many at once is a wait, any other refusal is not', () => {
  assert.equal(isTooMany({ status: 429 }), true); assert.equal(isTooMany({ status: 400, code: 'over_email_send_rate_limit' }), true);
  for (const e of [null, undefined, {}, { status: 422, code: 'weak_password' }]) assert.equal(isTooMany(e), false);
});

test('whose address: the website says, else Amazon does, and only a real one', () => {
  const by = (headers, sourceIp) => personAddress({ headers, requestContext: { identity: { sourceIp } } });
  assert.equal(by({ 'X-Person-Address': '102.89.1.2' }, '3.3.3.3'), '102.89.1.2');
  assert.equal(by({ 'x-person-address': '102.89.1.2, 10.0.0.1' }, '3.3.3.3'), '102.89.1.2');
  assert.equal(by({ 'x-person-address': 'me\r\nx: y' }, '3.3.3.3'), '3.3.3.3');
  assert.equal(by({}, '2c0f:f5c0::1'), '2c0f:f5c0::1');
  assert.equal(personAddress({}), null); assert.equal(personAddress(undefined), null);
});

test('the address goes along only with a new-style secret key', () => {
  assert.equal(forPerson(undefined, '102.89.1.2'), null); assert.equal(forPerson('eyJold', '102.89.1.2'), null); assert.equal(forPerson('sb_secret_x', null), null);
  assert.equal(forPerson('sb_secret_x', '102.89.1.2')[1].global.headers['Sb-Forwarded-For'], '102.89.1.2');
});
