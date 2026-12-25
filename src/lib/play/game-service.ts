import type { BackendUserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import type { BackendTransactionModel } from '@/models/transaction-model';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { fetchWithTimeout, withTimeout } from '@/utils/timeout';
import { JOIN_URL, LEAVE_URL } from './endpoints';

/**
 * Joining, leaving and reading a game, with no React (ACADEMIX_PLAN Part X, row 1). Both join screens use
 * it, so a refusal reads the same everywhere. Everything it calls comes in through `GameDeps`, so
 * `game-service.test.ts` runs it against fakes.
 *
 * The rule that matters: a join whose answer never arrived may still have been charged. So a lost or
 * unreadable answer is never reported as a failure until the server has been asked which game the player
 * is in (`readActive`). The server refuses a second entry in the same topic, so asking again is safe.
 */

export type BackendGame = BackendUserDisplayQuizTopicModel;

export type JoinRequest = {
  topicsId: string;
  challengeId: string;
  /** The open game to join; null opens one (or joins the one already open) for this entry. */
  poolsId: string | null;
  locale: string;
  pin?: string | null;
};

export type JoinOutcome =
  | { kind: 'joined'; game: BackendGame; transaction: BackendTransactionModel | null }
  | { kind: 'pinRequired' }
  | { kind: 'pinNotSet' }
  | { kind: 'pinWrong'; attemptsLeft: number }
  | { kind: 'pinLocked'; until: string | null }
  /** The game to join is not there any more (closed, or removed). */
  | { kind: 'gone' }
  /** The server said no: `status` is worded by join-words' joinFailureKey. */
  | { kind: 'refused'; status: string }
  | { kind: 'signedOut' }
  /** No answer, and the player is not in the game: nothing was taken. */
  | { kind: 'notSent' }
  /** No answer, and the server could not be asked either: it may have gone through. */
  | { kind: 'unknown' };

export type LeaveOutcome = { kind: 'left'; poolsId: string | null } | { kind: 'started' } | { kind: 'signedOut' } | { kind: 'failed' };

/** A read that says whether it was answered: "no game" and "couldn't ask" are different things. */
export type Read<T> = { ok: true; value: T } | { ok: false };

export interface GameDeps {
  token(): Promise<string | null>;
  post(url: string, jwt: string, body: unknown): Promise<unknown>;
  rpc(name: string, args: Record<string, unknown>): Promise<{ data: unknown; error: { code?: string } | null }>;
}

const JOIN_DEADLINE_MS = 20_000;
const READ_DEADLINE_MS = 12_000;

export const browserGameDeps: GameDeps = {
  token: ensureSession,
  post: async (url, jwt, body) => {
    const res = await fetchWithTimeout(url, {
      method: 'POST',
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    }, JOIN_DEADLINE_MS, 'game request');
    return res.json();
  },
  rpc: async (name, args) => {
    const { data, error } = await withTimeout(supabaseBrowser.rpc(name, args), READ_DEADLINE_MS, name);
    return { data, error };
  },
};

type JoinAnswer = {
  status?: string | null;
  quiz_pool?: BackendGame | null;
  transaction_details?: BackendTransactionModel | null;
  attempts_left?: number | null;
  locked_until?: string | null;
  not_set?: boolean | null;
};

const isIn = (status: string) => status === 'PoolStatus.engaged' || status === 'PoolStatus.this_active' || status === 'PoolStatus.duplicate';

/** The game the player is in now (null = in none), or `ok: false` when the server could not be asked. */
export async function readActiveGame(locale: string, deps: GameDeps = browserGameDeps): Promise<Read<BackendGame | null>> {
  try {
    const { data, error } = await deps.rpc('get_active_quiz', { p_locale: locale });
    if (error) return { ok: false };
    return { ok: true, value: (data as BackendGame | null) ?? null };
  } catch {
    return { ok: false };
  }
}

/** One open game by its id (null = not open to this player). */
export async function readGame(poolsId: string, locale: string, deps: GameDeps = browserGameDeps): Promise<Read<BackendGame | null>> {
  try {
    const { data, error } = await deps.rpc('get_quiz_pool', { p_locale: locale, p_pools_id: poolsId });
    if (!error) return { ok: true, value: (data as BackendGame | null) ?? null };
    // Until _launch_01 is applied the function is not there: look in the open games, as before.
    if (error.code !== 'PGRST202') return { ok: false };
    const list = await deps.rpc('fetch_public_quizzes', {
      p_locale: locale, p_limit_by: 200, p_type: 'public', p_after_quiz_topics: { sort_id: null, direction: 'oldest' },
    });
    if (list.error) return { ok: false };
    const found = ((list.data ?? []) as BackendGame[]).find((g) => g.pools_details?.pools_id === poolsId);
    return { ok: true, value: found ?? null };
  } catch {
    return { ok: false };
  }
}

/** No usable answer to a join: ask which game the player is in before saying anything. */
async function reconcile(request: JoinRequest, deps: GameDeps): Promise<JoinOutcome> {
  const active = await readActiveGame(request.locale, deps);
  if (!active.ok) return { kind: 'unknown' };
  if (active.value && active.value.topics_id === request.topicsId) return { kind: 'joined', game: active.value, transaction: null };
  return { kind: 'notSent' };
}

export async function joinGame(request: JoinRequest, deps: GameDeps = browserGameDeps): Promise<JoinOutcome> {
  const jwt = await deps.token();
  if (!jwt) return { kind: 'signedOut' };

  let answer: JoinAnswer;
  try {
    answer = (await deps.post(JOIN_URL, jwt, {
      topicsId: request.topicsId,
      challengeId: request.challengeId,
      poolsId: request.poolsId,
      locale: request.locale,
      ...(request.pin ? { userPin: request.pin } : {}),
    })) as JoinAnswer;
  } catch {
    return reconcile(request, deps);
  }

  const status = answer?.status ?? '';
  if (isIn(status)) {
    // "Already in this game" comes back without the game, so it is read.
    return answer.quiz_pool
      ? { kind: 'joined', game: answer.quiz_pool, transaction: answer.transaction_details ?? null }
      : reconcile(request, deps);
  }
  if (status === 'PoolStatus.pinRequired') return { kind: 'pinRequired' };
  if (status === 'PoolStatus.pinError') {
    if (answer.not_set) return { kind: 'pinNotSet' };
    const left = answer.attempts_left ?? 0;
    return left > 0 ? { kind: 'pinWrong', attemptsLeft: left } : { kind: 'pinLocked', until: answer.locked_until ?? null };
  }
  if (status === 'PoolStatus.pool_no_longer_available') return { kind: 'gone' };
  // A server fault (or an answer with no status, such as a gateway timeout) may come after the charge.
  if (!status || status === 'PoolStatus.error') return reconcile(request, deps);
  return { kind: 'refused', status };
}

export async function leaveGame(locale: string, deps: GameDeps = browserGameDeps): Promise<LeaveOutcome> {
  const jwt = await deps.token();
  if (!jwt) return { kind: 'signedOut' };
  try {
    const answer = (await deps.post(LEAVE_URL, jwt, { locale })) as { status?: string; pools_id?: string | null } | null;
    if (answer?.status === 'PoolActive.success' || answer?.status === 'PoolActive.no_active') return { kind: 'left', poolsId: answer.pools_id ?? null };
    if (answer?.status === 'PoolActive.blocked') return { kind: 'started' };
  } catch {
    // Fall through: the answer was lost, so ask.
  }
  const active = await readActiveGame(locale, deps);
  return active.ok && !active.value ? { kind: 'left', poolsId: null } : { kind: 'failed' };
}
