// node --test aws-export/lambda/create_academix_pin/code/pin-rules.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pinProblem } from './pin-rules.mjs';

test('good PINs pass, a leading 0 included', () => {
  assert.equal(pinProblem('482917'), null);
  assert.equal(pinProblem('048291'), null);
  assert.equal(pinProblem('112233'), null);
});

test('not 6 digits', () => {
  for (const bad of ['', '48291', '4829170', '48a917', ' 482917']) assert.equal(pinProblem(bad), 'PIN_FORMAT', bad);
});

test('guessable, as the apps refuse', () => {
  for (const weak of ['111111', '123456', '012345', '987654', '121212', '123123']) assert.equal(pinProblem(weak), 'PIN_WEAK', weak);
});
