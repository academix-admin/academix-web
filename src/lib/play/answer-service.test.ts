import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ ensureSession: vi.fn() }));
import { askQuestion, sendAnswer, type AnswerDeps } from './answer-service';

type Step = { status: string; question_status?: string } | 'error' | 'throw' | 'hang';

/** A server that plays `steps` in order (the last one repeats), and a clock that only waiting moves. */
function world(steps: Step[]) {
  let clock = 0;
  let calls = 0;
  const waits: { at: number; go: () => void }[] = [];
  const deps: AnswerDeps = {
    now: () => clock,
    wait: (ms) => new Promise((resolve) => { waits.push({ at: clock + ms, go: resolve }); }),
    rpc: async () => {
      const step = steps[Math.min(calls, steps.length - 1)];
      calls += 1;
      if (step === 'throw') throw new Error('network');
      if (step === 'hang') return new Promise(() => {});
      if (step === 'error') return { data: null, error: { code: '500' } };
      return { data: step, error: null };
    },
  };
  const run = async <T>(work: Promise<T>): Promise<T> => {
    let done = false;
    void work.finally(() => { done = true; });
    for (let i = 0; i < 200 && !done; i += 1) {
      await new Promise((r) => { setImmediate(r); });
      if (done) break;
      waits.sort((a, b) => a.at - b.at);
      const next = waits.shift();
      if (next) { clock = Math.max(clock, next.at); next.go(); }
    }
    return work;
  };
  return { deps, run, calls: () => calls, clock: () => clock };
}
const args = { p_locale: 'en', p_submission: {} };

describe('sendAnswer', () => {
  it('says right or wrong from the server', async () => {
    const a = world([{ status: 'Submission.success', question_status: 'Question.completed' }]);
    expect(await a.run(sendAnswer(args, 10_000, a.deps))).toEqual({ kind: 'marked', right: true });
    const b = world([{ status: 'Submission.success', question_status: 'Question.failed' }]);
    expect(await b.run(sendAnswer(args, 10_000, b.deps))).toEqual({ kind: 'marked', right: false });
  });

  it('sends again after a lost request, an error and a hang', async () => {
    for (const bad of ['throw', 'error', 'hang'] as Step[]) {
      const w = world([bad, { status: 'Submission.success', question_status: 'Question.completed' }]);
      expect(await w.run(sendAnswer(args, 20_000, w.deps))).toEqual({ kind: 'marked', right: true });
      expect(w.calls()).toBe(2);
    }
  });

  it('a resend that finds it already saved is saved, not a miss', async () => {
    const w = world(['throw', { status: 'Submission.duplicate' }]);
    expect(await w.run(sendAnswer(args, 20_000, w.deps))).toEqual({ kind: 'marked', right: null });
  });

  it('gives up only once the server would refuse it, and says it was not sent', async () => {
    const w = world(['throw']);
    expect(await w.run(sendAnswer(args, 10_000, w.deps))).toEqual({ kind: 'notSent' });
    expect(w.calls()).toBeGreaterThan(4);
    expect(w.clock()).toBeLessThanOrEqual(12_500);
  });

  it('tries at least once when sent on the last tick', async () => {
    const w = world([{ status: 'Submission.success', question_status: 'Question.completed' }]);
    expect(await w.run(sendAnswer(args, -100, w.deps))).toEqual({ kind: 'marked', right: true });
  });

  it('does not repeat an answer the server has judged', async () => {
    const closed = world([{ status: 'Submission.no_active' }]);
    expect(await closed.run(sendAnswer(args, 10_000, closed.deps))).toEqual({ kind: 'closed' });
    const bad = world([{ status: 'Submission.error' }]);
    expect(await bad.run(sendAnswer(args, 10_000, bad.deps))).toEqual({ kind: 'notSent' });
    expect(closed.calls() + bad.calls()).toBe(2);
  });
});

describe('askQuestion', () => {
  it('gets through on a later try', async () => {
    const w = world(['throw', 'hang', { status: 'Question.served' }]);
    expect(await w.run(askQuestion('quiz_next_question', {}, w.deps))).toEqual({ status: 'Question.served' });
  });
  it('is null after three', async () => {
    const w = world(['error']);
    expect(await w.run(askQuestion('quiz_next_question', {}, w.deps))).toBeNull();
    expect(w.calls()).toBe(3);
  });
});
