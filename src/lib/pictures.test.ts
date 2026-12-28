import { describe, expect, it, vi } from 'vitest';
vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
import { closest, cutFor, moved, WHOLE } from './pictures';

describe('cutFor', () => {
  it('keeps all of a picture already in shape', () => expect(cutFor(1600, 900, 16 / 9)).toEqual({ x: 0, y: 0, w: 1600, h: 900 }));
  it('cuts the sides of a wide one, the top and bottom of a tall one', () => {
    expect(cutFor(2000, 500, 2)).toEqual({ x: 500, y: 0, w: 1000, h: 500 });
    expect(cutFor(500, 2000, 1)).toEqual({ x: 0, y: 750, w: 500, h: 500 });
  });
  it('never leaves the picture, however far it is dragged', () => {
    expect(cutFor(500, 2000, 1, { x: 0.5, y: -3, zoom: 1 }).y).toBe(0);
    expect(cutFor(500, 2000, 1, { x: 0.5, y: 9, zoom: 1 }).y).toBe(1500);
  });
  it('comes closer with the middle kept, and stops where it would blur', () => {
    const near = moved(1600, 900, 16 / 9, WHOLE, { zoom: 2 });
    expect(cutFor(1600, 900, 16 / 9, near)).toEqual({ x: 400, y: 225, w: 800, h: 450 });
    expect(moved(1600, 900, 16 / 9, WHOLE, { zoom: 99 }).zoom).toBe(4);
    expect(closest(400, 300, 4 / 3)).toBe(1.5);
  });
  it('is dragged with the finger, up to the edge', () => {
    const near = moved(1600, 900, 16 / 9, WHOLE, { zoom: 2 });
    expect(cutFor(1600, 900, 16 / 9, moved(1600, 900, 16 / 9, near, { x: 0.25 })).x).toBe(200);
    expect(cutFor(1600, 900, 16 / 9, moved(1600, 900, 16 / 9, near, { x: 5, y: -5 }))).toEqual({ x: 0, y: 450, w: 800, h: 450 });
  });
});
