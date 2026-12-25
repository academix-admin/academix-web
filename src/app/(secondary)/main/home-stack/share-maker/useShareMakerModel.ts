'use client';

import { useCallback, useState } from 'react';
import { useUserData } from '@/lib/stacks/user-stack';
import { useMyShareQuizzes, useShareDraft } from '@/lib/stacks/share-stack';
import { shareService } from '@/lib/share/share-service';
import {
  boxStep, buildingProblem, draftProblem, emptyBuilding, errorKey, fromQuestion, starterDraft, toQuestion,
  SHARE_MAX_QUESTIONS, type Building, type DraftQuiz,
} from '@/lib/share/share-rules';
import { feedService } from '@/lib/feed/feed-service';
import { dressProblem, feedErrorKey, feedTitle, type FeedDress } from '@/lib/feed/feed-rules';
import { useDemandState } from '@academix-admin/state-stack';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

export type BoxMode = 'build' | 'title' | 'note';
const UNDRESSED: FeedDress = { topic: null, scene: null, beat: null };

/**
 * Making a quiz about yourself (share loop S3; the server is share_create_quiz), through ONE box
 * (store-manager's rule: no page of fields). The box asks for a question, then each choice, Enter
 * after each; the right answer is a tap on its chip; Done adds the question to the list above. An
 * added question goes back into the box to edit. "Change title" turns the same box into the title.
 * The draft, the question in the box included, is kept on this device until published.
 *
 * `feed`: for the quiz feed instead (Part XI): one question is enough, its title is optional, and it needs a subject, a picture and
 * a beat (`dress`) before it can go out.
 */
export function useShareMakerModel(titleFor: (firstName: string) => string, groupId: string | null = null, feed = false, lang = 'en') {
  const { userData } = useUserData();
  const usersId = userData?.usersId ?? null;
  const firstName = userData ? capitalize(getLastNameOrSingle(userData.usersNames)) : '';
  const { draft, setDraft } = useShareDraft(usersId, starterDraft(feed ? '' : titleFor(firstName)), feed ? 'feed' : 'share');
  const [dress, , setDress] = useDemandState<FeedDress>(UNDRESSED, { key: `feed-dress:${usersId ?? 'none'}`, scope: 'secondary_flow', deps: [usersId] });
  const { mine, reload: reloadMine } = useMyShareQuizzes(usersId);
  const [text, setText] = useState('');
  const [mode, setMode] = useState<BoxMode>('build');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [made, setMade] = useState<{ code: string; title: string; quizId: string } | null>(null);

  const building: Building = draft.building ?? emptyBuilding();
  const step = boxStep(building);
  const editingAt = building.at;

  const edit = useCallback((change: (d: DraftQuiz) => void) => {
    setDraft((prev) => {
      const next: DraftQuiz = JSON.parse(JSON.stringify(prev));
      change(next);
      return next;
    });
    setError(null);
  }, [setDraft]);

  /** Enter in the box: the title, the question, or the next choice. */
  const submitBox = useCallback(() => {
    const value = text.trim();
    if (mode === 'title') {
      if (value.length >= 3 && value.length <= 80) { edit((d) => { d.title = value; }); setMode('build'); setText(''); }
      else setError('share_problem_title');
      return;
    }
    if (mode === 'note') {
      edit((d) => { if (d.building) d.building.note = value; });
      setMode('build'); setText('');
      return;
    }
    if (!value) return;
    if (step === 'question') {
      if (value.length > 160) { setError('share_problem_question'); return; }
      edit((d) => { d.building = { ...(d.building ?? emptyBuilding()), body: value }; });
    } else if (step === 'choice') {
      if (value.length > 80) { setError('share_problem_option'); return; }
      edit((d) => { const b = d.building ?? emptyBuilding(); b.options.push(value); d.building = b; });
    }
    setText('');
  }, [text, mode, step, edit]);

  /** Done: the question in the box joins the list (back at its place when it was being edited). */
  const addQuestion = useCallback(() => {
    const problem = buildingProblem(building);
    if (problem) { setError(problem); return; }
    edit((d) => {
      const q = toQuestion(building);
      if (building.at !== null && building.at <= d.questions.length) d.questions.splice(building.at, 0, q);
      else d.questions.push(q);
      d.building = null;
    });
    setText('');
    setMode('build');
  }, [building, edit]);

  const problem = feed ? draftProblem({ ...draft, title: feedTitle(draft) }, 1) ?? dressProblem(dress) : draftProblem(draft);
  const publish = useCallback(async (): Promise<boolean> => {
    if (problem || busy) { setError(problem); return false; }
    setBusy(true);
    const r = feed ? await feedService.make(draft, dress, lang) : await shareService.create(draft, groupId);
    setBusy(false);
    if (!r.ok) { setError(feed ? feedErrorKey(r.error) : errorKey(r.error)); return false; }
    setMade({ code: r.data.code, title: feed ? feedTitle(draft) : draft.title.trim(), quizId: r.data.quiz_id });
    setDraft(starterDraft(feed ? '' : titleFor(firstName)));
    if (feed) setDress(UNDRESSED);
    reloadMine();
    return true;
  }, [draft, problem, busy, setDraft, titleFor, firstName, reloadMine, groupId, feed, dress, lang, setDress]);

  return {
    draft, building, step, mode, text, busy, error, made, mine, reloadMine, editingAt,
    problem,
    dress,
    /** A subject brings its own picture and beat; either can be changed after. */
    setTopic: (key: string) => { setDress((d) => ({ topic: key, scene: !d.scene || d.scene === d.topic ? key : d.scene, beat: !d.beat || d.beat === d.topic ? key : d.beat })); setError(null); },
    setScene: (key: string) => { setDress((d) => ({ ...d, scene: key })); setError(null); },
    setBeat: (key: string) => { setDress((d) => ({ ...d, beat: key })); setError(null); },
    startNote: () => { setMode('note'); setText(building.note ?? ''); },
    buildingReady: buildingProblem(building) === null,
    canAdd: draft.questions.length < SHARE_MAX_QUESTIONS || editingAt !== null,
    setText: (v: string) => { setText(v); setError(null); },
    submitBox,
    addQuestion,
    /** An idea chip starts the question in the box. */
    startFromIdea: (idea: string) => { edit((d) => { d.building = { ...emptyBuilding(), body: idea }; }); setMode('build'); setText(''); },
    markRight: (i: number) => edit((d) => { if (d.building) d.building.right = i; }),
    removeChoice: (i: number) => edit((d) => {
      const b = d.building; if (!b) return;
      b.options.splice(i, 1);
      if (b.right === i) b.right = null; else if (b.right !== null && b.right > i) b.right -= 1;
    }),
    /** Clears the question in the box (an edited one goes back to its place unchanged). */
    cancelBuilding: () => edit((d) => {
      const b = d.building;
      if (b && b.at !== null && buildingProblem(b) === null) d.questions.splice(Math.min(b.at, d.questions.length), 0, toQuestion(b));
      d.building = null;
    }),
    editQuestion: (i: number) => edit((d) => {
      const target = d.questions[i];
      // A question already in the box goes back to its place first; find the tapped one again after.
      if (d.building && buildingProblem(d.building) === null && d.building.at !== null) {
        d.questions.splice(Math.min(d.building.at, d.questions.length), 0, toQuestion(d.building));
      }
      const at = d.questions.indexOf(target);
      const [q] = d.questions.splice(at, 1);
      d.building = fromQuestion(q, at);
    }),
    removeQuestion: (i: number) => edit((d) => { d.questions.splice(i, 1); }),
    changeTitle: () => { setMode('title'); setText(draft.title); setError(null); },
    cancelTitle: () => { setMode('build'); setText(''); },
    setSeconds: (v: number) => edit((d) => { d.seconds = v; }),
    publish,
    close: async (quizId: string) => {
      const r = await shareService.close(quizId);
      if (!r.ok) setError(errorKey(r.error));
      reloadMine();
    },
    startAnother: () => setMade(null),
  };
}
