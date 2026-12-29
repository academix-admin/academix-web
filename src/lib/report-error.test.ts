import { describe, it, expect } from 'vitest';
import { placeOf, worthReporting } from './report-error';

describe('what is reported', () => {
  it('the place says which page, never which person or game', () => {
    expect(placeOf('/quiz/3f2b8c1a-1111-4222-8333-444455556666')).toBe('/quiz/:id');
    expect(placeOf('/q/ab3dkm9z')).toBe('/q/:code');
    expect(placeOf('/play/ab3dkm9z')).toBe('/play/:code');
    expect(placeOf('/consent/AbC123')).toBe('/consent/:token');
  });
  it('a lost connection is not a fault', () => {
    for (const m of ['TypeError: Failed to fetch', 'AbortError: The operation was aborted', 'Script error.', '']) expect(worthReporting(m)).toBe(false);
  });
  it('each failure once, ten at most a visit', () => {
    expect(worthReporting('TypeError: a')).toBe(true);
    expect(worthReporting('TypeError: a')).toBe(false);
    for (let i = 0; i < 20; i++) worthReporting(`E ${i}`);
    expect(worthReporting('TypeError: b')).toBe(false);
  });
});
