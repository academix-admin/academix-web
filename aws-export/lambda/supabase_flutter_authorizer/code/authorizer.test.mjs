// node --test code/authorizer.test.mjs   (from this Lambda's folder)
// Guests (anonymous sign-in, share loop) are refused; a real account is allowed; a bad token is refused.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import jwt from 'jsonwebtoken';

process.env.SUPABASE_SECRET_KEY = 'test-secret-for-authorizer';
const { handler, isGuest } = await import('./index.mjs');

const arn = 'arn:aws:execute-api:eu-north-1:1:api/prod/POST/make-payment';
const call = (claims, key = process.env.SUPABASE_SECRET_KEY) => handler({
  methodArn: arn,
  headers: { Authorization: `Bearer ${jwt.sign(claims, key, { algorithm: 'HS256' })}` },
  requestContext: { identity: { sourceIp: '127.0.0.1' } },
});
const effect = (p) => p.policyDocument.Statement[0].Effect;

test('a guest token is refused, even with role authenticated', async () => {
  const p = await call({ sub: 'g1', role: 'authenticated', is_anonymous: true, session_id: 's' });
  assert.equal(effect(p), 'Deny');
});

test('a real account is allowed and carries its user id', async () => {
  const p = await call({ sub: 'u1', role: 'authenticated', is_anonymous: false, session_id: 's' });
  assert.equal(effect(p), 'Allow');
  assert.equal(p.context.user_id, 'u1');
});

test('a token without the claim (older sessions) is a real account', async () => {
  const p = await call({ sub: 'u2', role: 'authenticated' });
  assert.equal(effect(p), 'Allow');
});

test('a token signed with another key is refused', async () => {
  const p = await call({ sub: 'u3', role: 'authenticated' }, 'wrong');
  assert.equal(effect(p), 'Deny');
});

test('isGuest reads the claim as boolean or string', () => {
  assert.equal(isGuest({ is_anonymous: true }), true);
  assert.equal(isGuest({ is_anonymous: 'true' }), true);
  assert.equal(isGuest({ is_anonymous: false }), false);
  assert.equal(isGuest({}), false);
});
