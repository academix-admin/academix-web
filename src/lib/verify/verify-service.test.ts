import { describe, expect, it, vi } from 'vitest';
vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
import { goodLink, goodNumber } from './verify-service';

describe('what a person sends to be verified', () => {
  it('takes a page address with or without https', () => {
    for (const l of ['instagram.com/player.one', ' https://x.com/player1 ', 'https://shop.ng', 'www.tiktok.com/@ada']) expect(goodLink(l), l).toBe(true);
  });
  it('refuses what an examiner could not safely open', () => {
    for (const l of ['', 'not a page', 'javascript:alert(1)', 'https://user:pass@site.com/x', 'https://site.com:8080/x', 'https://localhost/x', 'https://site.com/<script>', `site.com/${'a'.repeat(200)}`]) expect(goodLink(l), l).toBe(false);
  });
  it('reads a CAC number however it is typed', () => {
    for (const n of ['RC 1234567', 'bn-123456', '1234567']) expect(goodNumber(n), n).toBe(true);
    for (const n of ['', 'hello', 'RC', '12', '12345678901']) expect(goodNumber(n), n).toBe(false);
  });
});
