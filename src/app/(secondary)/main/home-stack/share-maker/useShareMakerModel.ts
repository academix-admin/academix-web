'use client';

import { useCallback, useState } from 'react';
import { useUserData } from '@/lib/stacks/user-stack';
import { useMyShareQuizzes, useShareDraft } from '@/lib/stacks/share-stack';
import { shareService } from '@/lib/share/share-service';
import {
  draftProblem, errorKey, starterDraft, SHARE_MAX_OPTIONS, SHARE_MAX_QUESTIONS, SHARE_MIN_OPTIONS,
  SHARE_MIN_QUESTIONS, type DraftQuiz,
} from '@/lib/share/share-rules';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

/**
 * Making a quiz about yourself (share loop S3; the server is share_create_quiz). The draft is kept on
 * this device (state-stack, scoped to the signed-in flow, cleared on sign-out), so leaving half-way
 * loses nothing. Rules are share-rules, the same as the server's.
 */
export function useShareMakerModel(prompts: string[], titleFor: (firstName: string) => string) {
  const { userData } = useUserData();
  const usersId = userData?.usersId ?? null;
  const firstName = userData ? capitalize(getLastNameOrSingle(userData.usersNames)) : '';
  const title = titleFor(firstName);
  const { draft, setDraft } = useShareDraft(usersId, starterDraft(title, prompts));
  const { mine, reload: reloadMine } = useMyShareQuizzes(usersId);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [made, setMade] = useState<{ code: string; title: string } | null>(null);

  const edit = useCallback((change: (d: DraftQuiz) => void) => {
    setDraft((prev) => {
      const next: DraftQuiz = JSON.parse(JSON.stringify(prev));
      change(next);
      return next;
    });
    setError(null);
  }, [setDraft]);

  const problem = draftProblem(draft);

  return {
    draft, problem, busy, error, made, mine, reloadMine,
    canAddQuestion: draft.questions.length < SHARE_MAX_QUESTIONS,
    canRemoveQuestion: draft.questions.length > SHARE_MIN_QUESTIONS,
    canAddOption: (qi: number) => draft.questions[qi].options.length < SHARE_MAX_OPTIONS,
    canRemoveOption: (qi: number) => draft.questions[qi].options.length > SHARE_MIN_OPTIONS,
    setTitle: (v: string) => edit((d) => { d.title = v; }),
    setSeconds: (v: number) => edit((d) => { d.seconds = v; }),
    setQuestion: (qi: number, v: string) => edit((d) => { d.questions[qi].body = v; }),
    setOption: (qi: number, oi: number, v: string) => edit((d) => { d.questions[qi].options[oi].body = v; }),
    markRight: (qi: number, oi: number) => edit((d) => { d.questions[qi].options.forEach((o, i) => { o.correct = i === oi; }); }),
    addQuestion: () => edit((d) => {
      if (d.questions.length >= SHARE_MAX_QUESTIONS) return;
      d.questions.push({ body: prompts[d.questions.length] ?? '', options: [{ body: '', correct: true }, { body: '', correct: false }] });
    }),
    removeQuestion: (qi: number) => edit((d) => { if (d.questions.length > SHARE_MIN_QUESTIONS) d.questions.splice(qi, 1); }),
    addOption: (qi: number) => edit((d) => { if (d.questions[qi].options.length < SHARE_MAX_OPTIONS) d.questions[qi].options.push({ body: '', correct: false }); }),
    removeOption: (qi: number, oi: number) => edit((d) => {
      const opts = d.questions[qi].options;
      if (opts.length <= SHARE_MIN_OPTIONS) return;
      const wasRight = opts[oi].correct;
      opts.splice(oi, 1);
      if (wasRight) opts[0].correct = true;
    }),
    /** Sends the quiz; on success the draft starts over and the link is shown. */
    publish: async (): Promise<boolean> => {
      if (problem || busy) { setError(problem); return false; }
      setBusy(true);
      const r = await shareService.create(draft);
      setBusy(false);
      if (!r.ok) { setError(errorKey(r.error)); return false; }
      setMade({ code: r.data.code, title: draft.title.trim() });
      setDraft(starterDraft(title, prompts));
      reloadMine();
      return true;
    },
    close: async (quizId: string) => {
      const r = await shareService.close(quizId);
      if (!r.ok) setError(errorKey(r.error));
      reloadMine();
    },
    startAnother: () => setMade(null),
  };
}
