import { describe, it, expect } from 'vitest';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { resolvedParams } from './resolved-params';

// Guard for the 22 Dec 2026 outage: an embedded page given `searchParams={Promise.resolve(...)}` made
// React's use() wait on a new promise every render ("async Client Component") and took Reward info
// down. USAGE_PATTERN: App-level shared pieces.
describe('resolvedParams', () => {
  it('returns the same promise for the same values, already fulfilled', async () => {
    const a = resolvedParams({ req: 'reward', to: 'friends' });
    const b = resolvedParams({ req: 'reward', to: 'friends' });
    expect(a).toBe(b);
    expect((a as unknown as { status: string }).status).toBe('fulfilled');
    expect(await a).toEqual({ req: 'reward', to: 'friends' });
  });

  it('no page passes Promise.resolve as searchParams', () => {
    const offenders: string[] = [];
    const walk = (dir: string) => {
      for (const name of readdirSync(dir)) {
        const p = join(dir, name);
        if (statSync(p).isDirectory()) { if (name !== 'node_modules') walk(p); continue; }
        if (!/\.(tsx|ts)$/.test(name) || name.endsWith('.test.ts')) continue;
        if (/searchParams=\{\s*Promise\.resolve\(/.test(readFileSync(p, 'utf8'))) offenders.push(p);
      }
    };
    walk(join(__dirname, '..'));
    expect(offenders).toEqual([]);
  });
});
