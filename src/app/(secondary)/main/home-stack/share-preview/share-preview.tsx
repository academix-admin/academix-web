'use client';

import { useCallback, useEffect, useState } from 'react';
import { useIsActiveStack, useIsTop, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import LookBack from '@/components/PlayStage/LookBack';
import { CARD_MS, TimeUp } from '@/components/PlayStage/Moment';
import PlayStage, { StageEnd, StageQuestion, StageResult, StageSaid, runOf, stageLook, stageMarked, type StageLog } from '@/components/PlayStage/PlayStage';
import { roundWords } from '@/lib/feed/feed-rules';
import { useUserData } from '@/lib/stacks/user-stack';
import { useShareDraft } from '@/lib/stacks/share-stack';
import { previewQuestions, starterDraft } from '@/lib/share/share-rules';
import AnswerArea, { QUESTION_TYPE } from '../../../quiz/answer-area';
import actions from '@/styles/actions.module.css';
import styles from './share-preview.module.css';

/** `card`: which question comes next. `open`: it is being answered. `marked`: what became of it. */
type Phase = { kind: 'card'; i: number } | { kind: 'open'; i: number; endsAt: number } | { kind: 'marked'; i: number; option: string | null } | { kind: 'done' };
const nothing = () => {};

/**
 * The maker plays their own draft before publishing (share loop S3): the picture, the beat and the clock their friends get, shuffled
 * the same way, then the score and every question with its right answer, so a wrong mark or a typo shows up now. Right or wrong is
 * said at once, which friends are not told until it closes. It runs on this device only: nothing is sent, nothing reaches the board.
 * The draft is read from its hook, not pushed.
 */
export default function SharePreview() {
  const { t } = useLanguage();
  const nav = useNav();
  useNavTitle(t('share_preview_title'));
  const { userData } = useUserData();
  const { draft } = useShareDraft(userData?.usersId ?? null, starterDraft(''));
  const title = draft.title.trim();

  // Shuffled once per draft (and again on "Try again"), as each player gets their own order.
  const [questions, setQuestions] = useState(() => previewQuestions(draft));
  const [phase, setPhase] = useState<Phase>({ kind: 'card', i: 0 });
  const [log, setLog] = useState<StageLog>({});
  const [now, setNow] = useState(() => Date.now());
  const again = useCallback(() => { setQuestions(previewQuestions(draft)); setLog({}); setPhase({ kind: 'card', i: 0 }); }, [draft]);
  useEffect(again, [again]);
  // Out of sight, the round and its beat wait at the question they were on.
  const onTop = useIsTop(), onStack = useIsActiveStack(), here = onTop && onStack;
  useEffect(() => { if (!here) setPhase((p) => (p.kind === 'open' ? { kind: 'card', i: p.i } : p)); }, [here]);

  const total = questions.length, i = phase.kind === 'done' ? total : phase.i, q = questions[i];
  const answer = useCallback((option: string | null) => {
    if (phase.kind !== 'open' || !q) return;
    const right = option === q.right, next = { ...log, [phase.i]: right };
    stageMarked(option === null ? 'timeUp' : right ? 'right' : 'wrong', runOf(next));
    setLog(next);
    setPhase({ kind: 'marked', i: phase.i, option });
  }, [phase, q, log]);

  useEffect(() => {
    if (!here || !total) return;
    if (phase.kind === 'card') {
      const id = window.setTimeout(() => { setNow(Date.now()); setPhase({ kind: 'open', i: phase.i, endsAt: Date.now() + draft.seconds * 1000 }); }, CARD_MS);
      return () => window.clearTimeout(id);
    }
    if (phase.kind === 'marked') {
      const id = window.setTimeout(() => setPhase(phase.i + 1 < total ? { kind: 'card', i: phase.i + 1 } : { kind: 'done' }), 1300);
      return () => window.clearTimeout(id);
    }
  }, [phase, here, total, draft.seconds]);
  useEffect(() => {
    if (phase.kind !== 'open') return;
    const tick = window.setInterval(() => setNow(Date.now()), 200), end = window.setTimeout(() => answer(null), Math.max(0, phase.endsAt - Date.now()));
    return () => { window.clearInterval(tick); window.clearTimeout(end); };
  }, [phase, answer]);

  const score = Object.values(log).filter(Boolean).length, done = phase.kind === 'done', marked = phase.kind === 'marked' ? phase : null;
  return (
    <div className={styles.frame} data-done={done || undefined}>
      <PlayStage
        topic={title || t('share_preview_title')} title={title || t('share_preview_title')} badge={t('share_preview_badge')} playing={here && !done && total > 0}
        between={phase.kind === 'card' && q ? { n: i + 1, total } : null} total={done ? 0 : total} at={i} log={log}
        clock={phase.kind === 'open' ? { left: Math.max(0, phase.endsAt - now), total: draft.seconds * 1000 } : null} endsAt={phase.kind === 'open' ? phase.endsAt : null}
        onLeave={() => nav.pop()} leaveLabel={t('share_back_to_edit')}
      >
        {!total ? <StageEnd title={t('share_problem_count')}><button type="button" className={stageLook.go} onClick={() => nav.pop()}>{t('share_back_to_edit')}</button></StageEnd>
          : done ? (
            <StageResult topic={title} score={`${score}/${total}`} words={t(roundWords(score, total))} best={score === total}>
              <div className={styles.result}>
                <p className={styles.note}>{t('share_preview_note')}</p>
                <button type="button" className={actions.primary} onClick={() => nav.pop()}>{t('share_back_to_edit')}</button>
                <button type="button" className={actions.secondary} onClick={again}>{t('share_preview_again')}</button>
                <LookBack items={questions.map((x, n) => ({ id: x.id, question: x.body, answer: x.options.find((o) => o.id === x.right)?.body ?? '', right: log[n] === true }))} />
              </div>
            </StageResult>
          ) : q && (
            <>
              <StageQuestion id={q.id} text={q.body || '…'}>
                <AnswerArea type={QUESTION_TYPE.one} options={q.options.map((o) => ({ options_id: o.id, options_identity: o.body || '…' }))} disabled={false}
                  picked={marked?.option ? [marked.option] : []} onPick={nothing} text="" onText={nothing} slider={0} onSlider={nothing}
                  onSend={(d) => answer(d[0].options_id)} reveal={marked ? { correct: [q.right] } : null} t={t} />
              </StageQuestion>
              {marked && marked.option === q.right && <StageSaid mark="right" words={null} topic={title} />}
              {marked && marked.option === null && <TimeUp brief />}
            </>
          )}
      </PlayStage>
    </div>
  );
}
