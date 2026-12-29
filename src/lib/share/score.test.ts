import { describe, expect, it } from 'vitest';
import { readQuestion, readScore, withQuestion, withScore } from './score';

describe('the score in a link', () => {
  it('reads two small numbers and refuses anything else', () => {
    expect(readScore('4-5')).toEqual({ n: 4, total: 5 });
    expect(readScore(['0-3'])).toEqual({ n: 0, total: 3 });
    for (const bad of ['6-5', '1-0', '4-5x', 'win-now', '100-100', '', null, undefined]) expect(readScore(bad), String(bad)).toBeNull();
  });
  it('is added before who sent it, and only when it is real', () => {
    expect(withScore('/play/ab3dkm9z', { n: 4, total: 5 })).toBe('/play/ab3dkm9z?s=4-5');
    expect(withScore('/a?x=1', { n: 1, total: 2 })).toBe('/a?x=1&s=1-2');
    expect(withScore('/a', null)).toBe('/a');
    expect(withScore('/a', { n: 9, total: 5 })).toBe('/a');
  });
});

describe('the question in a link', () => {
  const id = '0a1b2c3d-1111-2222-3333-444455556666';
  it('is the first eight of its id, and nothing else gets in', () => {
    expect(withQuestion('/play/ab3dkm9z', id)).toBe('/play/ab3dkm9z?q=0a1b2c3d');
    expect(withQuestion('/play/ab3dkm9z?s=4-5', id)).toBe('/play/ab3dkm9z?s=4-5&q=0a1b2c3d');
    expect(withQuestion('/play/ab3dkm9z', null)).toBe('/play/ab3dkm9z');
    expect(withQuestion('/play/ab3dkm9z', 'not-an-id')).toBe('/play/ab3dkm9z');
    expect(readQuestion('0a1b2c3d')).toBe('0a1b2c3d');
    for (const bad of ['0A1B2C3D', '0a1b2c3', "0a1b2c3d'--", '', undefined]) expect(readQuestion(bad), String(bad)).toBeNull();
  });
});
