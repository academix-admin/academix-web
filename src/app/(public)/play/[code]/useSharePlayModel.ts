'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useShareBoard, useShareComments, useShareInvite, useShareQuiz } from '@/lib/stacks/share-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import {
  ensureGuestSession, joinQuizChannel, sessionKind, shareDevice, shareService,
  type SharePresence, type ShareResult, type ShareReviewItem, type ShareStep,
} from '@/lib/share/share-service';
import { errorKey, nameOk, ranOut, tidyName } from '@/lib/share/share-rules';

export type SharePhase = 'card' | 'name' | 'playing' | 'result' | 'review';
type Play = {
  phase: SharePhase;
  step: ShareStep | null;
  attemptId: string | null;
  seconds: number;
  result: ShareResult | null;
  review: ShareReviewItem[] | null;
  guest: boolean;
};
const START: Play = { phase: 'card', step: null, attemptId: null, seconds: 20, result: null, review: null, guest: false };

/**
 * The shared quiz page's view model (ACADEMIX_PLAN Part VIII §10, S3). The server marks and times
 * everything; this keeps the phase, the current question and a countdown that sends "no answer" when
 * it runs out. A guest session is made only when someone presses Start. When a guest finishes, the
 * device keeps a claim ticket, so signing up later carries the score over.
 */
export function useSharePlayModel(code: string) {
  const { quiz, reload: reloadQuiz } = useShareQuiz(code);
  const { board, reload: reloadBoard } = useShareBoard(code, 20);
  const { comments, reload: reloadComments, loadMore: moreComments } = useShareComments(code);
  const { userData } = useUserData();
  const { invite, setInvite } = useShareInvite();

  // Someone without an account opened this quiz: its maker is who invited them, should they sign up.
  // A later quiz by someone else replaces it; the same maker keeps an earlier Remove.
  const owner = quiz.data?.owner;
  const quizTitle = quiz.data?.title;
  useEffect(() => {
    if (!owner?.username || !quizTitle || userData || quiz.data?.me?.is_owner) return;
    const username = owner.username.replace(/^@/, '');
    if (invite?.username === username) return;
    setInvite({ username, names: owner.names, title: quizTitle, dismissed: false });
  }, [owner, quizTitle, userData, quiz.data?.me?.is_owner, invite?.username, setInvite]);
  const [play, , setPlay] = useDemandState<Play>(START, { key: `share-play:${code}`, scope: 'share_flow', persist: false, deps: [code] });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [name, setName] = useState('');
  const [live, setLive] = useState(true);
  // A question comes with its clock (`clock`), and runs from when the screen opens it (`begin`, then `deadline`): never more than the server allows.
  const [clock, setClock] = useState<{ from: number; ms: number } | null>(null);
  const [deadline, setDeadline] = useState<number | null>(null);
  const [resuming, setResuming] = useState(false);
  /** Right or not, for the questions already behind them when this started (a feed quiz says so). */
  const [past, setPast] = useState<boolean[]>([]);
  /** The number of a question whose time ran out while they were away: said on the next card. */
  const [lost, setLost] = useState<number | null>(null);
  const [people, setPeople] = useState<SharePresence[]>([]);
  const resumed = useRef(false);
  const channelRef = useRef<ReturnType<typeof joinQuizChannel> | null>(null);

  const [watching, setWatching] = useState(false);   // the board or the comments are open
  const joined = watching || play.phase === 'playing' || play.phase === 'result';
  // One live channel for someone playing or watching, not for everyone who opens the link: a link that goes round the country is
  // read by far more people than play it, and each open channel is held by the server. Board and comments follow the server's broadcasts, presence shows
  // who is here and playing. Everything re-reads when the page comes back to the front. No polling.
  useEffect(() => {
    if (!joined) return;
    const channel = joinQuizChannel(code, {
      onBoard: () => { reloadBoard(); reloadQuiz(); },
      onComment: () => reloadComments(),
      onLive: setLive,
      onPresence: setPeople,
    });
    channelRef.current = channel;
    const onVisible = () => { if (document.visibilityState === 'visible') { reloadBoard(); reloadQuiz(); reloadComments(); } };
    document.addEventListener('visibilitychange', onVisible);
    return () => { channel.leave(); channelRef.current = null; document.removeEventListener('visibilitychange', onVisible); };
  }, [code, joined, reloadBoard, reloadQuiz, reloadComments]);

  // What this page shares about itself: a name once it has one (a guest's, or the account's
  // username), and whether it is playing right now.
  const myName = play.guest ? tidyName(name || shareDevice.name()) : (userData?.usersUsername ?? '').replace(/^@/, '');
  useEffect(() => {
    channelRef.current?.track({ name: myName || null, playing: play.phase === 'playing' });
  }, [myName, play.phase, joined]);

  const showStep = useCallback((step: ShareStep, seconds: number, attemptId: string, guest: boolean) => {
    setPlay((p) => ({ ...p, phase: 'playing', step, seconds, attemptId, guest, result: null }));
    setDeadline(null);
    setClock({ from: Date.now() + (step.starts_in_ms ?? 0), ms: step.left_ms ?? seconds * 1000 });
  }, [setPlay]);
  const begin = useCallback(() => { if (clock) setDeadline(Math.min(Date.now(), clock.from) + clock.ms); }, [clock]);

  const finish = useCallback(async (result: ShareResult, guest: boolean) => {
    setPlay((p) => ({ ...p, phase: 'result', step: null, result, guest }));
    if (guest) {
      const t = await shareService.claimTicket();
      if (t.ok) shareDevice.saveTicket(t.data.ticket);
    }
    reloadBoard();
    reloadQuiz();
  }, [setPlay, reloadBoard, reloadQuiz]);

  const start = useCallback(async (guestName: string | null) => {
    setBusy(true);
    setError(null);
    const r = await shareService.start(code, guestName);
    if (!r.ok) { setBusy(false); setError(errorKey(r.error)); if (r.error === 'share_already_played') { resumed.current = false; reloadQuiz(); } return; }
    const guest = (await sessionKind()) === 'guest', at = r.data, id = at.attempt_id!, seconds = at.seconds ?? 20;
    if (!ranOut(at)) { setBusy(false); setPast(at.log ?? []); showStep(at, seconds, id, guest); return; }
    const on = await shareService.answer(id, null);
    setBusy(false);
    if (!on.ok) { setError(errorKey(on.error)); return; }
    if (at.log) setPast([...at.log, false]);
    if (on.data.done) { void finish(on.data, guest); return; }
    setLost(at.index + 1);
    showStep(on.data, seconds, id, guest);
  }, [code, finish, reloadQuiz, showStep]);

  // Coming back to a quiz part-way through picks up at the same question (its clock kept running).
  useEffect(() => {
    const attempt = quiz.data?.me?.attempt;
    if (resumed.current || !attempt) return;
    resumed.current = true;
    if (attempt.done) {
      const result: ShareResult = { done: true, correct: attempt.correct, total: quiz.data!.questions, ms: attempt.ms, rank: attempt.rank ?? 0, players: board.data?.players ?? 0 };
      // A guest coming back to their result still needs "Sign up to keep your score".
      void sessionKind().then((kind) => setPlay((p) => ({ ...p, phase: 'result', result, guest: kind === 'guest' })));
    } else {
      void start(null);
    }
  }, [quiz.data, board.data?.players, setPlay, start]);

  /** An answer that didn't get through: ask the server where they are, and go on from there. */
  const resume = useCallback(async () => { setResuming(true); await start(null); setResuming(false); }, [start]);

  const startAs = useCallback(async (guestName: string) => {
    setBusy(true);
    setError(null);
    const session = await ensureGuestSession();
    if (!session.ok) { setBusy(false); setError(session.error); return; }
    shareDevice.saveName(tidyName(guestName));
    await start(tidyName(guestName));
  }, [start]);

  /** Play: a real account starts at once, and so does a guest this phone already knows; anyone else is asked for a name first. */
  const pressPlay = useCallback(async () => {
    if ((await sessionKind()) === 'account') return start(null);
    const known = shareDevice.name();
    if (nameOk(known)) return startAs(known);
    setPlay((p) => ({ ...p, phase: 'name' }));
  }, [setPlay, start, startAs]);

  const submitName = useCallback(async () => {
    if (!nameOk(name)) { setError('share_err_name'); return; }
    await startAs(name);
  }, [name, startAs]);

  const answer = useCallback(async (optionId: string | null) => {
    if (!play.attemptId || busy) return;
    setBusy(true);
    setDeadline(null); setClock(null); setLost(null);
    const r = await shareService.answer(play.attemptId, optionId);
    setBusy(false);
    if (!r.ok) { setError(errorKey(r.error)); return; }
    if (!r.data.done) { showStep(r.data, play.seconds, play.attemptId, play.guest); return; }
    void finish(r.data, play.guest);
  }, [play.attemptId, play.seconds, play.guest, busy, showStep, finish]);

  // Time up: the server would mark a late answer wrong anyway; this sends "no answer" on time.
  useEffect(() => {
    if (deadline === null || play.phase !== 'playing') return;
    const left = deadline - Date.now();
    const timer = window.setTimeout(() => { void answer(null); }, Math.max(0, left));
    return () => window.clearTimeout(timer);
  }, [deadline, play.phase, answer]);

  const openReview = useCallback(async () => {
    setBusy(true);
    const r = await shareService.review(code);
    setBusy(false);
    if (!r.ok) { setError(errorKey(r.error)); return; }
    setPlay((p) => ({ ...p, phase: 'review', review: r.data }));
  }, [code, setPlay]);

  return {
    quiz, board, comments, people, play, busy, error, name, live, deadline, ready: clock !== null && !busy, resuming, begin, resume, past, lost,
    reloadComments, moreComments,
    setName, setWatching, pressPlay, submitName, answer, openReview,
    backToResult: () => setPlay((p) => ({ ...p, phase: p.result ? 'result' : 'card' })),
    cancelName: () => setPlay((p) => ({ ...p, phase: 'card' })),
    refresh: () => { reloadBoard(); reloadQuiz(); },
    clearError: () => setError(null),
  };
}
