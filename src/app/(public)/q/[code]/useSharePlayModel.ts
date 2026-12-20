'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useShareBoard, useShareQuiz } from '@/lib/stacks/share-stack';
import {
  ensureGuestSession, onBoardChange, sessionKind, shareDevice, shareService,
  type ShareResult, type ShareReviewItem, type ShareStep,
} from '@/lib/share/share-service';
import { errorKey, nameOk, tidyName } from '@/lib/share/share-rules';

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
  const [play, , setPlay] = useDemandState<Play>(START, { key: `share-play:${code}`, scope: 'share_flow', persist: false, deps: [code] });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [name, setName] = useState('');
  const [live, setLive] = useState(true);
  const [deadline, setDeadline] = useState<number | null>(null);
  const resumed = useRef(false);

  // The board follows the server's broadcast, and re-reads when the page comes back to the front.
  useEffect(() => {
    const off = onBoardChange(code, () => { reloadBoard(); reloadQuiz(); }, setLive);
    const onVisible = () => { if (document.visibilityState === 'visible') { reloadBoard(); reloadQuiz(); } };
    document.addEventListener('visibilitychange', onVisible);
    return () => { off(); document.removeEventListener('visibilitychange', onVisible); };
  }, [code, reloadBoard, reloadQuiz]);

  const showStep = useCallback((step: ShareStep, seconds: number, attemptId: string, guest: boolean) => {
    setPlay((p) => ({ ...p, phase: 'playing', step, seconds, attemptId, guest, result: null }));
    setDeadline(Date.now() + seconds * 1000);
  }, [setPlay]);

  const start = useCallback(async (guestName: string | null) => {
    setBusy(true);
    setError(null);
    const r = await shareService.start(code, guestName);
    setBusy(false);
    if (!r.ok) { setError(errorKey(r.error)); if (r.error === 'share_already_played') reloadQuiz(); return; }
    const guest = (await sessionKind()) === 'guest';
    showStep(r.data, r.data.seconds ?? 20, r.data.attempt_id!, guest);
  }, [code, reloadQuiz, showStep]);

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

  /** Play: a real account starts at once; anyone else is asked for a name first. */
  const pressPlay = useCallback(async () => {
    if ((await sessionKind()) === 'account') return start(null);
    setName((n) => n || shareDevice.name());
    setPlay((p) => ({ ...p, phase: 'name' }));
  }, [setPlay, start]);

  const submitName = useCallback(async () => {
    if (!nameOk(name)) { setError('share_err_name'); return; }
    setBusy(true);
    setError(null);
    const session = await ensureGuestSession();
    if (!session.ok) { setBusy(false); setError('share_err_guest'); return; }
    shareDevice.saveName(tidyName(name));
    await start(tidyName(name));
  }, [name, start]);

  const answer = useCallback(async (optionId: string | null) => {
    if (!play.attemptId || busy) return;
    setBusy(true);
    setDeadline(null);
    const r = await shareService.answer(play.attemptId, optionId);
    setBusy(false);
    if (!r.ok) { setError(errorKey(r.error)); return; }
    if (!r.data.done) { showStep(r.data, play.seconds, play.attemptId, play.guest); return; }
    const result = r.data;
    setPlay((p) => ({ ...p, phase: 'result', step: null, result }));
    if (play.guest) {
      const t = await shareService.claimTicket();
      if (t.ok) shareDevice.saveTicket(t.data.ticket);
    }
    reloadBoard();
    reloadQuiz();
  }, [play.attemptId, play.seconds, play.guest, busy, showStep, setPlay, reloadBoard, reloadQuiz]);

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
    quiz, board, play, busy, error, name, live, deadline,
    setName, pressPlay, submitName, answer, openReview,
    backToResult: () => setPlay((p) => ({ ...p, phase: p.result ? 'result' : 'card' })),
    cancelName: () => setPlay((p) => ({ ...p, phase: 'card' })),
    refresh: () => { reloadBoard(); reloadQuiz(); },
    clearError: () => setError(null),
  };
}
