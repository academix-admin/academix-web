import { describe, expect, it } from 'vitest';
import { asksInDart, asksInTs, liveFunctions, wrong } from './contracts.mjs';

const live = new Map([['tell_us', [[{ name: 'p_kind', must: true }, { name: 'p_body', must: false }]]], ['two_ways', [[{ name: 'p_a', must: true }], [{ name: 'p_b', must: true }]]]]);
const say = (code) => asksInTs(code).map((a) => wrong(a, live)), dart = (code) => asksInDart(code).map((a) => wrong(a, live));

describe('what the database would refuse', () => {
  it('a function it does not have', () => expect(say("db.rpc('not_there', {})")).toEqual(['the database has no function of this name']));
  it('a name it does not take', () => expect(say("db.rpc('tell_us', { p_kind: 1, p_text: 2 })")).toEqual(['it does not take p_text']));
  it('a name left out', () => expect(say("db.rpc('tell_us', { p_body: 1 }); db.rpc('tell_us')")).toEqual(['it also needs p_kind', 'it also needs p_kind']));
  it('is quiet when it fits, in any of its ways', () => expect(say("db.rpc('tell_us', { p_kind: 1 }); db.rpc(x ? 'two_ways' : 'tell_us', { ...all }); db.rpc('two_ways', { p_b: 1 })")).toEqual([null, null, null, null]));
  it('a helper may add names of its own, never wrong ones', () => expect(say("ask('tell_us', { p_body: 1 }); ask('tell_us', { p_text: 1 }); open('some_page', { id: 1 })")).toEqual([null, 'it does not take p_text']));
  it('reads the app the same way, and skips what is commented out', () => expect(dart("c.rpc('tell_us', params: {'p_kind': 1, if (x) 'p_text': 2});\n// c.rpc('gone_now');\nc.rpc<dynamic>('two_ways', params: {'p_b': [1, 2]});\n_ask('tell_us', {'p_body': 1});")).toEqual(['it does not take p_text', null, null]));
  it('reads the live functions with what each must be given', () => {
    const f = liveFunctions(); expect(f.size).toBeGreaterThan(400);
    expect(f.get('tell_desk')[0]).toEqual([{ name: 'p_state', must: false }, { name: 'p_after', must: false }, { name: 'p_find', must: false }]);
  });
});
