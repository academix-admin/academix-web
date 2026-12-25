import { browserGameDeps, type GameDeps } from './game-service';

/**
 * Questions and answers over a bad network, with no React (ACADEMIX_PLAN Part X, row 3). A live game does
 * not wait, so nothing here gives up on the first lost request: an answer is sent again until the server
 * has it or its time is truly gone, and the player is told which happened. "Time's up" is only ever said
 * when time ran out. Sending twice is safe: the server keeps the first and says `Submission.duplicate`.
 */

export type AnswerOutcome =
  /** The server has it. `right` is null when a resend found it already saved (its mark was in the lost reply). */
  | { kind: 'marked'; right: boolean | null }
  /** The game closed first. */
  | { kind: 'closed' }
  /** It never got there in time, or the server could not take it. */
  | { kind: 'notSent' };

export interface AnswerDeps {
  rpc: GameDeps['rpc'];
  wait(ms: number): Promise<void>;
  now(): number;
}

export const browserAnswerDeps: AnswerDeps = {
  rpc: browserGameDeps.rpc,
  wait: (ms) => new Promise((resolve) => { setTimeout(resolve, ms); }),
  now: () => Date.now(),
};

/** submit_question_tracker takes an answer up to 3 s past the limit; stop a little inside that. */
const GRACE_MS = 2_500;
const TRY_MS = 5_000;
const PAUSES_MS = [300, 700, 1_500, 2_500];

const within = <T>(work: Promise<T>, ms: number, wait: AnswerDeps['wait']): Promise<T | null> =>
  Promise.race([work.catch(() => null), wait(ms).then(() => null)]);

/** Send an answer whose question closes at `endsAt` (this device's clock). */
export async function sendAnswer(args: { p_locale: string; p_submission: unknown }, endsAt: number, deps: AnswerDeps = browserAnswerDeps): Promise<AnswerOutcome> {
  const until = endsAt + GRACE_MS;
  for (let i = 0; ; i += 1) {
    const left = until - deps.now();
    if (i > 0 && left <= 0) return { kind: 'notSent' };
    const reply = await within(deps.rpc('submit_question_tracker', args), Math.max(1_000, Math.min(TRY_MS, left)), deps.wait);
    const data = reply && !reply.error ? (reply.data as { status?: string; question_status?: string | null } | null) : null;
    switch (data?.status) {
      case 'Submission.success':
      case 'Submission.duplicate':
        return { kind: 'marked', right: data.question_status ? data.question_status === 'Question.completed' : null };
      case 'Submission.no_active': return { kind: 'closed' };
      case 'Submission.error': return { kind: 'notSent' };
      default:
    }
    const pause = PAUSES_MS[Math.min(i, PAUSES_MS.length - 1)];
    if (deps.now() + pause >= until) return { kind: 'notSent' };
    await deps.wait(pause);
  }
}

/** A question read (the next question, its options), tried three times. Null when none was answered. */
export async function askQuestion<T>(name: 'quiz_next_question' | 'quiz_reveal_options' | 'result_quiz_pool_update', args: Record<string, unknown>, deps: AnswerDeps = browserAnswerDeps): Promise<T | null> {
  for (let i = 0; i < 3; i += 1) {
    if (i > 0) await deps.wait(PAUSES_MS[i]);
    const reply = await within(deps.rpc(name, args), TRY_MS, deps.wait);
    if (reply && !reply.error && reply.data) return reply.data as T;
  }
  return null;
}
