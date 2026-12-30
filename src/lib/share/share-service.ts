import { getSiteUrl } from '@/lib/site-url';
import type { SealKind } from '@/components/Seal/Seal';
import { supabaseBrowser } from '@/lib/supabase/client';
import { reportError } from '@/lib/report-error';
import { signInGateStatus } from '@/utils/gate';
import { draftPayload, startRefusal, type DraftQuiz } from './share-rules';

/**
 * The share loop's server calls (ACADEMIX_PLAN Part VIII §10, S2/S3). Every one is a share_* function,
 * the only thing a guest session may call. Results are `{ ok, data }` or `{ ok: false, error }` with the
 * server's error code (share-rules `errorKey` turns it into words).
 */

export type ShareOwner = { username: string; names: string; image: string | null; seal?: SealKind };
export type ShareMine = { is_owner: boolean; attempt: null | { attempt_id: string; done: boolean; correct: number; ms: number; rank: number | null } };
export type ShareQuiz = {
  quiz_id: string; code: string; title: string; cover: string | null; seconds: number;
  status: 'open' | 'closed'; questions: number; plays: number; created_at: string;
  owner: ShareOwner | null; me: ShareMine | null;
};
export type ShareQuestion = { id: string; body: string; options: { id: string; body: string }[] };
/** `starts_in_ms`: the question's clock waits this long, for the pause before it (_pace_01). `left_ms`: what its clock still has then. */
export type ShareStep = { attempt_id?: string; index: number; total: number; seconds?: number; served_at: string; starts_in_ms?: number; left_ms?: number; log?: boolean[] | null; question: ShareQuestion };
export type ShareResult = { done: true; correct: number; total: number; ms: number; rank: number; players: number };
export type ShareAnswer = ({ done: false } & ShareStep) | ShareResult;
export type ShareRow = { rank: number; name: string; guest: boolean; image: string | null; correct: number; total: number; ms: number; is_me: boolean };
export type ShareBoard = { code: string; title: string; status: string; players: number; rows: ShareRow[]; me: null | { rank: number; correct: number; total: number; ms: number } };
export type ShareReviewItem = { body: string; options: { id: string; body: string; correct: boolean }[]; chosen: string | null };
/** A comment or a reply. `replies` (top-level only) and `parent`/`reply_to` (replies only) come with
 * threads (_share_05); before that migration they are absent and the page shows flat comments. */
export type ShareComment = {
  id: string; name: string; image: string | null; body: string; created_at: string; mine: boolean; by_maker: boolean;
  replies?: number; parent?: string; reply_to?: string | null;
};
export type ShareReplies = { rows: ShareComment[]; more: boolean };
export type ShareComments = { rows: ShareComment[]; more: boolean; can_post: boolean; is_maker: boolean };
export type MyShareQuiz = { quiz_id: string; code: string; title: string; status: string; plays: number; created_at: string };
/** 5.4j: groups (Class 3B, Youth Fellowship): quizzes for the group and a leaderboard over all of them. */
export type ShareGroupHost = { users_names?: string; users_username?: string; users_image?: string | null } | null;
export type ShareGroupItem = { group_id: string; name: string; code: string | null; mine: boolean; members: number; quizzes: number; host: ShareGroupHost };
export type ShareGroupQuiz = { quiz_id: string; code: string; title: string; status: string; plays: number; created_at: string; played: boolean };
export type ShareGroupRow = { rank: number; name: string; right: number; ms: number; played: number; you: boolean };
export type ShareGroup = { status: string; group_id: string; name: string; mine: boolean; code: string | null; closed: boolean; host: ShareGroupHost;
  members: number; quizzes: ShareGroupQuiz[]; leaderboard: ShareGroupRow[] };

export type Outcome<T> = { ok: true; data: T } | { ok: false; error: string };

async function call<T>(fn: string, args: Record<string, unknown> = {}): Promise<Outcome<T>> {
  const { data, error } = await supabaseBrowser.rpc(fn, args);
  if (error) return { ok: false, error: error.message };
  return { ok: true, data: data as T };
}

export const shareService = {
  getQuiz: (code: string) => call<ShareQuiz>('share_get_quiz', { p_code: code }),
  leaderboard: (code: string, limit = 20) => call<ShareBoard>('share_leaderboard', { p_code: code, p_limit: limit }),
  start: (code: string, name: string | null) => call<ShareStep>('share_start', { p_code: code, p_name: name, ...(shareDevice.first(code) ? { p_first: shareDevice.first(code) } : {}) }),
  answer: (attemptId: string, optionId: string | null) => call<ShareAnswer>('share_answer', { p_attempt: attemptId, p_option: optionId }),
  review: (code: string) => call<ShareReviewItem[]>('share_review', { p_code: code }),
  create: (d: DraftQuiz, groupId?: string | null) =>
    call<{ quiz_id: string; code: string }>('share_create_quiz', groupId ? { ...draftPayload(d), p_group_id: groupId } : draftPayload(d)),
  myGroups: () => call<{ status: string; groups: ShareGroupItem[] }>('share_my_groups'),
  groupCreate: (name: string) => call<{ status: string; group_id?: string; code?: string }>('share_group_create', { p_name: name }),
  groupJoin: (code: string) => call<{ status: string; group_id?: string }>('share_group_join', { p_code: code }),
  groupLeave: (groupId: string) => call<{ status: string }>('share_group_leave', { p_group_id: groupId }),
  group: (groupId: string) => call<ShareGroup>('share_group_get', { p_group_id: groupId }),
  myQuizzes: () => call<MyShareQuiz[]>('share_my_quizzes'),
  close: (quizId: string) => call<{ quiz_id: string; status: string }>('share_close_quiz', { p_quiz_id: quizId }),
  claimTicket: () => call<{ ticket: string }>('share_claim_ticket'),
  comments: (code: string, before?: { at: string; id: string }) =>
    call<ShareComments>('share_comments', { p_code: code, p_before: before?.at ?? null, p_before_id: before?.id ?? null, p_limit: 30 }),
  postComment: (code: string, body: string, parent?: string | null) =>
    call<{ id: string; parent?: string | null }>('share_post_comment', parent ? { p_code: code, p_body: body, p_parent: parent } : { p_code: code, p_body: body }),
  replies: (commentId: string, after?: { at: string; id: string }) =>
    call<ShareReplies>('share_comment_replies', { p_comment_id: commentId, p_after: after?.at ?? null, p_after_id: after?.id ?? null, p_limit: 20 }),
  reportComment: (id: string) => call<{ reported: boolean; hidden: boolean }>('share_report_comment', { p_comment_id: id }),
  hideComment: (id: string) => call<{ hidden: boolean }>('share_hide_comment', { p_comment_id: id }),
  claim: (ticket: string) => call<{ moved: number }>('share_claim', { p_ticket: ticket }),
};

/** What kind of session this browser has: none, a guest (anonymous sign-in) or a real account. */
export async function sessionKind(): Promise<'none' | 'guest' | 'account'> {
  const { data } = await supabaseBrowser.auth.getSession();
  const user = data.session?.user;
  if (!user) return 'none';
  return user.is_anonymous ? 'guest' : 'account';
}

/** A guest session for playing a shared quiz: made only when someone presses Play, never on open. Its error is an i18n key. */
export async function ensureGuestSession(): Promise<Outcome<null>> {
  if ((await sessionKind()) !== 'none') return { ok: true, data: null };
  const { error } = await supabaseBrowser.auth.signInAnonymously();
  if (!error) return { ok: true, data: null };
  const answered = !!error.status;
  const key = startRefusal(error, answered && error.status !== 429 ? await signInGateStatus('en') : null);
  if (answered) reportError(new Error(`guest refused: ${error.status} ${error.code ?? ''} ${error.message}`), 'guest-start');
  return { ok: false, error: key };
}

/**
 * The guest's claim ticket, kept on this device until an account hands it in (share_claim). Taken
 * when a guest finishes a quiz, so a guest session can be dropped any time without losing scores.
 */
const TICKET_KEY = 'ax:share-claim';
const NAME_KEY = 'ax:guest-name';
let goingTo: string | null = null;
const firsts = new Map<string, { q: string; o: string; ms: number }>();
const firstWords = new Map<string, string>();
export const shareDevice = {
  saveTicket(ticket: string) { try { localStorage.setItem(TICKET_KEY, ticket); } catch { /* storage off */ } },
  ticket(): string | null { try { return localStorage.getItem(TICKET_KEY); } catch { return null; } },
  clearTicket() { try { localStorage.removeItem(TICKET_KEY); } catch { /* storage off */ } },
  saveName(name: string) { try { localStorage.setItem(NAME_KEY, name); } catch { /* storage off */ } },
  /** The quiz whose Play was just pressed on a card: its page opens on the first question. */
  go(code: string | null) { goingTo = code; },
  /** What they answered on the quiz's card in the feed: it counts, so playing the quiz goes on from the next question. */
  keepFirst(code: string, a: { q: string; o: string; ms: number }, words: string) { firsts.set(code, a); firstWords.set(code, words); },
  firstWords: (code: string) => firstWords.get(code),
  first: (code: string) => firsts.get(code),
  isGoing: (code: string) => goingTo === code,
  name(): string { try { return localStorage.getItem(NAME_KEY) ?? ''; } catch { return ''; } },
};

/** Someone on a quiz page, as presence shows them: a name once they have one, and whether playing. */
export type SharePresence = { name: string | null; playing: boolean };

/**
 * One Realtime channel per open quiz page (`share:<code>`): the server's broadcasts (someone finished:
 * `leaderboard`; someone commented: `comment`) and presence ("playing now", how many are here). `live`
 * reports the connection; on reconnecting, `onBoard` and `onComment` run once so nothing missed stays
 * missed (no polling). `track` updates what this page shares about itself; nothing is stored.
 */
export function joinQuizChannel(
  code: string,
  on: {
    onBoard: () => void;
    onComment: () => void;
    onLive?: (connected: boolean) => void;
    onPresence?: (people: SharePresence[]) => void;
  },
) {
  let wasDown = false;
  let me: SharePresence = { name: null, playing: false };
  let joined = false;
  const key = typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID() : String(Math.random());
  const channel = supabaseBrowser.channel(`share:${code}`, { config: { presence: { key } } });
  channel
    .on('broadcast', { event: 'leaderboard' }, () => on.onBoard())
    .on('broadcast', { event: 'comment' }, () => on.onComment())
    .on('presence', { event: 'sync' }, () => {
      const state = channel.presenceState<SharePresence>();
      on.onPresence?.(Object.values(state).map((metas) => metas[0]).filter(Boolean) as SharePresence[]);
    })
    .subscribe((status) => {
      const up = status === 'SUBSCRIBED';
      on.onLive?.(up);
      if (up) {
        joined = true;
        void channel.track(me);
        if (wasDown) { on.onBoard(); on.onComment(); }
      } else {
        wasDown = true;
      }
    });
  return {
    track(next: SharePresence) {
      me = next;
      if (joined) void channel.track(me);
    },
    leave() { void supabaseBrowser.removeChannel(channel); },
  };
}

/** The public link of a quiz. */
export function quizUrl(code: string): string {
  return `${getSiteUrl()}/play/${code}`;
}
