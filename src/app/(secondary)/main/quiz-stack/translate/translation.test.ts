import { describe, expect, it } from 'vitest';
import { missing, type Item } from './translation';

const item = (o: Partial<Item> = {}): Item => ({ translation_id: 't', kind: 'question', from: 'en', into: 'fr', from_name: 'Anglais', into_name: 'Français', reason: null, words: {},
  source: { text: 'Is it hot?', why: 'Because the sun is near.', options: [{ id: 'a', text: 'Yes' }, { id: 'b', text: 'No' }] }, ...o });
describe('a translation is whole before it is sent', () => {
  it('asks for the question, the answers, then the reason', () => {
    const all = { text: 'Fait-il chaud ?', options: { a: 'Oui', b: 'Non' }, why: 'Car le soleil est proche.' };
    expect(missing(item(), {})).toBe('text');
    expect(missing(item(), { text: ' is it HOT? ' })).toBe('same');
    expect(missing(item(), { ...all, options: { a: 'Oui' } })).toBe('options');
    expect(missing(item(), { ...all, options: { a: 'Oui', b: 'oui ' } })).toBe('twice');
    expect(missing(item(), { ...all, why: 'Car' })).toBe('why');
    expect(missing(item(), all)).toBeNull();
  });
  it('a name may stay the same, and has nothing else to fill', () => {
    expect(missing(item({ kind: 'topic', source: { text: 'Football', options: [] } }), { text: 'Football' })).toBeNull();
  });
});
