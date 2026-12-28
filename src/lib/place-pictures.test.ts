import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { placePicture, type Place } from './place-pictures';

describe('pictures of places', () => {
  const files = readdirSync('public/pictures');
  it('every place has a file', () => {
    for (const p of ['guide_play', 'guide_about', 'guide_payout', 'guide_rates', 'guide_rewards', 'guide_rules', 'front_answer', 'front_make', 'front_practise', 'front_prize', 'front_rewards', 'front_earn', 'front_group', 'front_fair', 'roles'] as Place[]) expect(existsSync(`public${placePicture(p)}`), p).toBe(true);
  });
  it('each is small, runs nothing, and keeps still for people who ask for less motion', () => {
    expect(files.length).toBeGreaterThan(0);
    for (const f of files) {
      const svg = readFileSync(`public/pictures/${f}`, 'utf8');
      expect(svg.length, f).toBeLessThan(12_000);
      expect(svg, f).not.toMatch(/<script|on\w+=|href=/i);
      expect(svg, f).toContain('prefers-reduced-motion');
    }
  });
});
