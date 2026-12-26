import { describe, expect, it, vi } from 'vitest';
vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
import { cutFor } from './pictures';

describe('cutFor', () => {
  it('keeps all of a picture already in shape', () => expect(cutFor(1600, 900, 16 / 9)).toEqual({ x: 0, y: 0, w: 1600, h: 900 }));
  it('cuts the sides of a wide one, the top and bottom of a tall one', () => {
    expect(cutFor(2000, 500, 2)).toEqual({ x: 500, y: 0, w: 1000, h: 500 });
    expect(cutFor(500, 2000, 1)).toEqual({ x: 0, y: 750, w: 500, h: 500 });
  });
  it('never leaves the picture, however far it is dragged', () => {
    expect(cutFor(500, 2000, 1, -3).y).toBe(0);
    expect(cutFor(500, 2000, 1, 9).y).toBe(1500);
  });
});
