import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));

import { checkEmail, type SignupDeps } from './signup-service';

const deps = (answer: { data: unknown; error: unknown } | Error): SignupDeps & { asked: string[] } => {
  const asked: string[] = [];
  return {
    asked,
    emailExists: async (email) => {
      asked.push(email);
      if (answer instanceof Error) throw answer;
      return answer;
    },
  };
};

describe('checkEmail', () => {
  it('free, trimmed before asking', async () => {
    const d = deps({ data: false, error: null });
    expect(await checkEmail('  ada@example.com ', d)).toEqual({ kind: 'free' });
    expect(d.asked).toEqual(['ada@example.com']);
  });

  it('taken', async () => {
    expect(await checkEmail('ada@example.com', deps({ data: true, error: null }))).toEqual({ kind: 'taken' });
  });

  it('a server error or a thrown error fails, instead of silently stopping', async () => {
    expect((await checkEmail('a@b.co', deps({ data: null, error: { message: 'gate' } }))).kind).toBe('failed');
    expect((await checkEmail('a@b.co', deps(new Error('offline')))).kind).toBe('failed');
  });
});
