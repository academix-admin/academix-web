'use client';

import { useCallback, useMemo, useState } from 'react';
import { useUserData } from '@/lib/stacks/user-stack';
import { useMyShareQuizzes, useShareDraft } from '@/lib/stacks/share-stack';
import { shareService } from '@/lib/share/share-service';
import {
  boxStep, buildingProblem, draftProblem, emptyBuilding, errorKey, fromQuestion, starterDraft, toQuestion,
  SHARE_MAX_QUESTIONS, type Building, type DraftQuiz,
} from '@/lib/share/share-rules';
import { feedService } from '@/lib/feed/feed-service';
import { dressProblem, feedErrorKey, feedTitle, type FeedDress } from '@/lib/feed/feed-rules';
import { isCode, recolour, suggest, suggestBeats } from '@/lib/pictures/looks';
import { useFeedList } from '@/lib/stacks/feed-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { quizMade } from '@/lib/stacks/effects';

/** What the one box is taking: the question and its choices, the question's words again, or why the answer is right. */
export type BoxMode = 'build' | 'question' | 'note';
/** Nothing written on the card yet. */
export const isBlank = (b: Building) => !b.body.trim() && b.options.length === 0;
const UNDRESSED: FeedDress = { topic: null, scene: null, beat: null };
const PICTURES_AT_ONCE = 6;
/** Which six are on offer; `scene` and `beat`: what they had when they asked for more, kept in view as the first of the six. */
const FIRST_SIX = { page: 0, colours: 0, beats: 0, scene: null, beat: null };
const keeping = (six: string[], mine: string | null) => (!mine || six.includes(mine) ? six : [mine, ...six.slice(0, -1)]);

/**
 * Making a quiz about yourself (share loop S3; the server is share_create_quiz), through ONE box
 * (store-manager's rule: no page of fields). The box asks for a question, then each choice, Enter
 * after each; the right answer is a tap on its chip; Done adds the question to the list above. An
 * added question goes back into the box to edit.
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
  const [at, , setAt] = useDemandState<number>(0, { key: `maker-at:${feed ? 'feed' : 'share'}:${usersId ?? 'none'}`, scope: 'secondary_flow', deps: [usersId, feed] });
  const { list: posted } = useFeedList(lang, 'mine', null, feed && !!usersId);
  const [more, setMore] = useState<{ page: number; colours: number; beats: number; scene: string | null; beat: string | null }>(FIRST_SIX);
  const { mine, reload: reloadMine } = useMyShareQuizzes(usersId);
  const [typed, setText] = useState('');
  const [mode, setMode] = useState<BoxMode>('build');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [made, setMade] = useState<{ code: string; title: string; quizId: string } | null>(null);

  const building: Building = draft.building ?? emptyBuilding();
  const step = boxStep(building);
  const editingAt = building.at;

  // The picture and the beat follow the words until one is picked by hand. None shows an answer, and the ones this person used go last.
  const all = useMemo(() => [...draft.questions, ...(building.body ? [building] : [])], [draft.questions, building]);
  const text = [draft.title, ...all.map((q) => q.body)].join(' ').trim(), picks = JSON.stringify(all.flatMap((q) => q.options.map((o) => (typeof o === 'string' ? o : o.body)))), used = posted.data?.quizzes;
  const offer = useMemo(() => {
    if (!feed || !dress.topic) return null;
    const lately = (used ?? []).slice(0, 24), pictures = suggest({ family: dress.topic, text, answers: JSON.parse(picks), used: lately.map((q) => q.scene), turn: more.colours });
    const from = (more.page * PICTURES_AT_ONCE) % pictures.length;
    return { first: pictures[0], pictures: keeping([...pictures, ...pictures].slice(from, from + PICTURES_AT_ONCE), more.scene), beats: keeping(suggestBeats(dress.topic, text, lately.map((q) => q.beat), more.beats), more.beat), beat: suggestBeats(dress.topic, text, lately.map((q) => q.beat))[0] };
  }, [feed, dress.topic, text, picks, used, more]);
  const look: FeedDress = { topic: dress.topic, scene: dress.scene && isCode(dress.scene) ? dress.scene : offer?.first ?? null, beat: dress.beat && isCode(dress.beat) ? dress.beat : offer?.beat ?? null };

  const edit = useCallback((change: (d: DraftQuiz) => void) => {
    setDraft((prev) => {
      const next: DraftQuiz = JSON.parse(JSON.stringify(prev));
      change(next);
      return next;
    });
    setError(null);
  }, [setDraft]);

  /** Enter in the box: the question, the next choice, or a note. */
  const submitBox = useCallback(() => {
    const value = typed.trim();
    if (mode === 'question') {
      if (!value || value.length > 160) { setError('share_problem_question'); return; }
      edit((d) => { if (d.building) d.building.body = value; });
      setMode('build'); setText('');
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
  }, [typed, mode, step, edit]);

  const problem = feed ? draftProblem({ ...draft, title: feedTitle(draft) }, 1) ?? dressProblem(look) : draftProblem(draft);
  const publish = useCallback(async (): Promise<boolean> => {
    if (problem || busy) { setError(problem); return false; }
    setBusy(true);
    const r = feed ? await feedService.make(draft, look, lang) : await shareService.create(draft, groupId);
    setBusy(false);
    if (!r.ok) { setError(feed ? feedErrorKey(r.error) : errorKey(r.error)); return false; }
    setMade({ code: r.data.code, title: feed ? feedTitle(draft) : draft.title.trim(), quizId: r.data.quiz_id });
    quizMade({ quiz_id: r.data.quiz_id, code: r.data.code, title: feed ? feedTitle(draft) : draft.title.trim(), groupId: feed ? null : groupId });
    setDraft(starterDraft(feed ? '' : titleFor(firstName)));
    if (feed) setDress(UNDRESSED);
    setAt(0);
    reloadMine();
    return true;
  }, [draft, problem, busy, setDraft, titleFor, firstName, reloadMine, groupId, feed, look.topic, look.scene, look.beat, lang, setDress, setAt]); // eslint-disable-line react-hooks/exhaustive-deps -- `look` is made again on every render

  return {
    draft, building, step, mode, text: typed, busy, error, made, mine, reloadMine, editingAt,
    problem,
    dress: look, offer, at, setAt,
    setTopic: (key: string) => { setDress((d) => ({ ...d, topic: key })); setMore(FIRST_SIX); setError(null); },
    setScene: (code: string) => { setDress((d) => ({ ...d, scene: code })); setError(null); },
    setBeat: (code: string) => { setDress((d) => ({ ...d, beat: code })); setError(null); },
    another: (what: 'page' | 'colours' | 'beats') => {
      const scene = what === 'colours' && look.scene ? recolour(look.scene) : look.scene;
      setDress((d) => ({ ...d, scene, beat: look.beat }));
      setMore((m) => ({ ...m, [what]: m[what] + 1, scene, beat: look.beat }));
    },
    startNote: () => { setMode('note'); setText(building.note ?? ''); },
    buildingReady: buildingProblem(building) === null,
    canAdd: draft.questions.length < SHARE_MAX_QUESTIONS || editingAt !== null,
    setText: (v: string) => { setText(v); setError(null); },
    submitBox,
    /** An idea chip starts the question in the box. */
    startFromIdea: (idea: string) => { edit((d) => { d.building = { ...emptyBuilding(), body: idea }; }); setMode('build'); setText(''); },
    markRight: (i: number) => edit((d) => { if (d.building) d.building.right = i; }),
    removeChoice: (i: number) => edit((d) => {
      const b = d.building; if (!b) return;
      b.options.splice(i, 1);
      if (b.right === i) b.right = null; else if (b.right !== null && b.right > i) b.right -= 1;
    }),
    /** The question on the card goes, new or added before. */
    dropBuilding: () => { edit((d) => { d.building = null; }); setMode('build'); setText(''); },
    /** Opens another question (its place in the whole list), or a blank one. The one on the card joins the list first; half a question stays put. */
    openQuestion: (i: number | null) => {
      const stuck = isBlank(building) ? null : buildingProblem(building);
      if (stuck) { setError(stuck); return; }
      edit((d) => {
        const b = d.building;            // the draft as it is now, so asking twice never drops a question
        if (b && !isBlank(b)) {
          if (b.at !== null && b.at <= d.questions.length) d.questions.splice(b.at, 0, toQuestion(b)); else d.questions.push(toQuestion(b));
        }
        d.building = null;
        if (i !== null && i < d.questions.length) { const [q] = d.questions.splice(i, 1); d.building = fromQuestion(q, i); }
      });
      setMode('build'); setText('');
    },
    rewriteQuestion: () => { setMode('question'); setText(building.body); },
    cancelBox: () => { setMode('build'); setText(''); setError(null); },
    setTitle: (v: string) => edit((d) => { d.title = v; }),
    setSeconds: (v: number) => edit((d) => { d.seconds = v; }),
    publish,
    /** Something outside the draft stopped it (a temporary account could not be made). */
    fail: (why: string) => setError(why),
    close: async (quizId: string) => {
      const r = await shareService.close(quizId);
      if (!r.ok) setError(errorKey(r.error));
      reloadMine();
    },
    startAnother: () => setMade(null),
  };
}
