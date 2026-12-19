// node --test aws-export/lambda/create_supabase_users/code/signup-core.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existingOwners, isAlreadyRegisteredError, isExistingAuthUser, padResponse, signupAnswer, MIN_RESPONSE_MS, SIGNUP_ANSWER } from './signup-core.mjs';

const accounts = [
  { users_email: 'ada@example.com', users_phone: '+2348011111111' },
  { users_email: 'obi@example.com', users_phone: '+2348022222222' },
];
const deps = {
  asked: [],
  async accountEmailsByEmail(emails) {
    this.asked.push(['email', emails]);
    return accounts.filter((a) => emails.includes(a.users_email)).map((a) => a.users_email);
  },
  async accountEmailsByPhone(phone) {
    this.asked.push(['phone', phone]);
    return accounts.filter((a) => a.users_phone === phone).map((a) => a.users_email);
  },
};

test('a new email and phone have no owners', async () => {
  assert.deepEqual(await existingOwners({ email: 'new@example.com', phone: '+2348099999999' }, deps), []);
});

test('an email already held tells that address, whatever case was typed', async () => {
  assert.deepEqual(await existingOwners({ email: ' Ada@Example.com ', phone: '+2348099999999' }, deps), ['ada@example.com']);
});

test("a phone already held tells the holder's email, never the new person's", async () => {
  assert.deepEqual(await existingOwners({ email: 'new@example.com', phone: '+2348022222222' }, deps), ['obi@example.com']);
});

test('both held by different accounts tells both, once each', async () => {
  const owners = await existingOwners({ email: 'ada@example.com', phone: '+2348022222222' }, deps);
  assert.deepEqual(owners.sort(), ['ada@example.com', 'obi@example.com']);
  assert.deepEqual(await existingOwners({ email: 'ada@example.com', phone: '+2348011111111' }, deps), ['ada@example.com']);
});

test("GoTrue's hidden existing user (no identities) counts as existing", () => {
  assert.equal(isExistingAuthUser({ id: 'x', identities: [] }), true);
  assert.equal(isExistingAuthUser({ id: 'x', identities: [{ id: 'i' }] }), false);
  assert.equal(isExistingAuthUser({ id: 'x' }), false);
  assert.equal(isExistingAuthUser(null), false);
});

test('every answer waits until the floor; a slow one does not wait more', async () => {
  const slept = [];
  await padResponse(1000, { now: () => 1100, sleep: async (ms) => slept.push(ms) });
  await padResponse(1000, { now: () => 1000 + MIN_RESPONSE_MS + 5, sleep: async (ms) => slept.push(ms) });
  assert.deepEqual(slept, [MIN_RESPONSE_MS - 100]);
});

test('created and existing get the very same response, with no user record', () => {
  const r = signupAnswer();
  assert.equal(r.statusCode, 200);
  assert.deepEqual(JSON.parse(r.body), { success: true, message: SIGNUP_ANSWER.message });
  assert.equal('user' in JSON.parse(r.body), false);
});

test("GoTrue's 'already registered' error counts as existing; other errors do not", () => {
  assert.equal(isAlreadyRegisteredError({ code: 'user_already_exists', message: 'User already registered' }), true);
  assert.equal(isAlreadyRegisteredError({ message: 'A user with this email address has already been registered' }), true);
  assert.equal(isAlreadyRegisteredError({ code: 'weak_password', message: 'Password should be at least 8 characters' }), false);
  assert.equal(isAlreadyRegisteredError(null), false);
});
