'use client';

import { useState } from 'react';
import { useToast } from '@academix-admin/toast';
import { useNav, useNavTitle, usePageLifecycle, Scaffold } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import cols from '@/styles/page-columns.module.css';
import actions from '@/styles/actions.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import { SHARE_MIN_QUESTIONS, SHARE_SECONDS, buildingProblem, shareText } from '@/lib/share/share-rules';
import { quizUrl, type MyShareQuiz } from '@/lib/share/share-service';
import { ShareRewardForm } from '@/lib/share/share-reward';
import { isBlank, useShareMakerModel } from './useShareMakerModel';
import Steps, { type Step } from '@/components/Steps/Steps';
import { feedTitle } from '@/lib/feed/feed-rules';
import { useUserData } from '@/lib/stacks/user-stack';
import { useFeedIntent, useFeedTopics } from '@/lib/stacks/feed-stack';
import { topicScene } from '@/lib/feed/topic-scene';
import { readBeat } from '@/lib/pictures/looks';
import { FeedDressing, FeedLook, TopicTiles } from './feed-dressing';
import QuestionCard from './question-card';
import styles from './share-maker.module.css';
import { useStepBack } from '@/hooks/useStepBack';

const IDEAS = ['share_prompt_1', 'share_prompt_2', 'share_prompt_3', 'share_prompt_4', 'share_prompt_5', 'share_prompt_6', 'share_prompt_7', 'share_prompt_8', 'share_prompt_9', 'share_prompt_10'];

/**
 * Make a quiz (share loop S3, and the feed's maker). Owner, 26 Dec 2026: it "looked too much". Now the questions are written on the
 * card people will meet, one box for everything, then one last look. The subject comes first in the feed; the picture, the beat, the
 * name and the time already have good answers, so only the last look opens them.
 */
export default function ShareMaker({ groupId = null, groupName = null, feed = false }: { groupId?: string | null; groupName?: string | null; feed?: boolean }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  const { userData } = useUserData();
  const title = t(feed ? 'fd_make' : 'share_maker_title');
  useNavTitle(title);
  // 5.4j: made for a group (its owner), or a quiz about yourself.
  const m = useShareMakerModel((name) => (groupId ? t('sg_default_title') : name ? t('share_default_title', { name }) : t('share_default_title_plain')), groupId, feed, lang);
  const { topics } = useFeedTopics(feed ? userData?.usersId : null, lang);
  const [, setFeedFirst] = useFeedIntent();
  usePageLifecycle(nav, { onResume: () => m.reloadMine() }, [m.reloadMine]);
  const closeDialog = useDialog();
  const [closing, setClosing] = useState<MyShareQuiz | null>(null);
  const [closeBusy, setCloseBusy] = useState(false);
  // Owner, 23 Dec: the maker and a growing list on one page looked unprofessional. One view at a time.
  const [view, setView] = useState<'new' | 'mine'>('new');
  const [allOpen, setAllOpen] = useState(false);

  const copy = async (code: string) => {
    try {
      await navigator.clipboard.writeText(quizUrl(code));
      toast.show({ id: 'share-copied', tone: 'success', message: t('share_copied') });
    } catch { /* no clipboard */ }
  };

  const b = m.building, blank = isBlank(b);
  const min = feed ? 1 : SHARE_MIN_QUESTIONS;
  const added = m.draft.questions.length, count = added + (blank ? 0 : 1);
  const used = new Set([...m.draft.questions.map((q) => q.body.trim()), b.body.trim()]);
  const ideas = feed ? [] : IDEAS.map((k) => t(k)).filter((idea) => !used.has(idea)).slice(0, 4);
  const scene = feed ? m.dress.scene ?? 'world' : topicScene(m.draft.title);
  const name = m.draft.title.trim(), nameOk = name.length >= 3 && name.length <= 80;
  const seconds = t('share_seconds_each', { s: m.draft.seconds });

  const steps: Step[] = [
    ...(feed ? [{
      id: 'topic', name: t('fd_topic'), title: t('mk_s_topic'), note: t('mk_s_topic_note'), ready: !!m.dress.topic, problem: t('fd_need_topic'),
      summary: topics.topics.find((x) => x.key === m.dress.topic)?.name ?? '',
      body: <TopicTiles topics={topics.topics} value={m.dress.topic} onPick={m.setTopic} />,
    }] : []),
    {
      id: 'questions', name: t('mk_questions'), title: t(feed ? 'mk_s_questions' : 'mk_s_about_you'), note: t(feed ? 'mk_s_questions_note' : 'mk_s_about_you_note'),
      ready: blank ? added >= min : m.buildingReady, problem: t(blank ? (feed ? 'mk_need_one' : 'share_problem_count') : buildingProblem(b) ?? 'share_problem_count'),
      summary: String(count),
      nextLabel: !blank && count < min ? t('mk_next_question', { n: count + 1, min }) : undefined,
      onNext: () => {
        if (m.text.trim()) { m.submitBox(); return true; }     // words still in the box go on the card first
        if (blank || !m.buildingReady) return false;
        m.openQuestion(null);
        return count < min;
      },
      body: <QuestionCard m={m} scene={scene} min={min} ideas={ideas} notes={feed}
        foot={!feed && !groupId && count === 0 ? <button type="button" className={styles.groupLine} onClick={() => nav.push('share_groups')}>{t('mk_group_line')}</button> : undefined} />,
    },
    ...(feed ? [{
      id: 'look', name: t('mk_look'), title: t('mk_s_look'), optional: true, ready: !!m.dress.scene && !!m.dress.beat,
      summary: m.dress.beat ? t(`fd_beat_${readBeat(m.dress.beat).song}`) : '',
      body: <><FeedLook text={m.draft.questions[0]?.body ?? t('fd_look_hint')} scene={m.dress.scene} /><FeedDressing dress={m.dress} pictures={m.offer?.pictures ?? []} beats={m.offer?.beats ?? []} onScene={m.setScene} onBeat={m.setBeat} onMore={m.another} /></>,
    }] : []),
    {
      id: 'name', name: t('mk_name'), title: t('mk_s_name'), optional: true, ready: feed ? !name || nameOk : nameOk, problem: t('share_problem_title'),
      summary: `${name || t('fd_title_auto')} · ${seconds}`,
      body: (
        <>
          <TextInput id="quiz-name" name="quiz-name" label={t('share_title_label')} hint={feed ? feedTitle(m.draft) || t('fd_title_auto') : t('share_title_label')} value={m.draft.title} onChange={m.setTitle} maxLength={80} classNames={authFieldClasses('default')} />
          <ChoiceChips<number>
            label={t('share_seconds_label')}
            options={SHARE_SECONDS.map((s) => ({ value: s, label: t('share_seconds_each', { s }) }))}
            value={m.draft.seconds}
            onChange={m.setSeconds}
            classNames={{ root: styles.chipsRoot, label: styles.label, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn }}
          />
        </>
      ),
    },
  ];
  const at = Math.min(m.at, steps.length), making = !m.made && !(view === 'mine' && !groupId);
  const optional = steps[at]?.optional;
  const back = useStepBack(!making || at === 0 ? null : at, () => {
    if (!making || at === 0) { void nav.pop(); return; }
    // An optional step was opened from the last look, and the last look follows the questions.
    m.setAt(optional ? steps.length : at >= steps.length ? steps.findIndex((s) => s.id === 'questions') : at - 1);
  });

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<div className={cols.appBar}><Header title={title} theme={theme} onBack={back} position="static" /></div>}
    >
      <div className={`${styles.content} ${making ? styles.making : ''}`}>
        {groupId ? (
          <p className={styles.forGroup}>{t('sg_making_for', { name: groupName ?? '' })}</p>
        ) : making && at > 0 ? null : (
          <ChoiceChips<'new' | 'mine'>
            label={t('sg_view')}
            options={[{ value: 'new', label: t(feed ? 'fd_new_quiz' : 'mk_new') }, { value: 'mine', label: t('mk_yours', { n: String((m.mine.data ?? []).length) }) }]}
            value={view}
            onChange={setView}
            classNames={{ root: styles.segRoot, label: styles.segLabel, group: styles.seg, chip: styles.segItem, chipSelected: styles.segOn }}
          />
        )}
        {view === 'mine' && !groupId ? null : m.made ? (
          <section className={styles.made} aria-live="polite">
            <h2 className={styles.h2}>{t(feed ? 'fd_posted' : 'share_made_title')}</h2>
            <p className={styles.muted}>{m.made.title}</p>
            <p className={styles.link}>{quizUrl(m.made.code)}</p>
            {/* 5.4j: put up a reward now, before anyone plays. Not in the feed: it shows the answers one by one. */}
            {!feed && <ShareRewardForm quizId={m.made.quizId} t={t} lang={lang} />}
            {feed && <button type="button" className={actions.primary} onClick={() => { setFeedFirst(m.made!.quizId); void nav.goToGroupId('quiz-stack').then((quiz) => quiz.popToRoot()); }}>{t('fd_see_it')}</button>}
            <div className={styles.row2}>
              <button type="button" className={feed ? actions.secondary : actions.primary} onClick={() => copy(m.made!.code)}>{t('share_copy_link')}</button>
              <a className={actions.secondary} href={`https://wa.me/?text=${encodeURIComponent(shareText(m.made.title, quizUrl(m.made.code)))}`} target="_blank" rel="noopener noreferrer">{t('share_whatsapp')}</a>
            </div>
            <div className={styles.row2}>
              <a className={actions.link} href={`/play/${m.made.code}`} target="_blank" rel="noopener noreferrer">{t(feed ? 'fd_open_page' : 'share_open_quiz')}</a>
              <button type="button" className={actions.link} onClick={m.startAnother}>{t('share_make_another')}</button>
            </div>
          </section>
        ) : (
          <Steps steps={steps} at={at} onAt={m.setAt} lastTitle={t(feed ? 'mk_l_feed' : 'mk_l_share')} lastNote={t(feed ? 'fd_make_yours' : 'mk_l_share_note')}
            preview={steps[at]?.id === 'questions' || optional ? undefined : <FeedLook text={feed ? m.draft.questions[0]?.body ?? t('fd_look_hint') : m.draft.title} scene={scene} />}
            finish={{ label: t(feed ? 'fd_post' : 'share_publish'), run: () => { void m.publish(); } }} finishing={m.busy} error={m.error && t(m.error)}>
            {!feed && <button type="button" className={actions.secondary} disabled={!!m.problem || m.busy} onClick={() => nav.push('share_preview')}>{t('share_try_first')}</button>}
          </Steps>
        )}

        {view === 'mine' && !groupId && (
        <section className={styles.mine} aria-label={t('share_my_quizzes')}>
          {(m.mine.data ?? []).length === 0 ? (
            <p className={styles.muted}>{m.mine.loading ? t('share_loading') : t('share_my_quizzes_empty')}</p>
          ) : (() => {
            const open = (m.mine.data ?? []).filter((q) => q.status === 'open');
            const closed = (m.mine.data ?? []).filter((q) => q.status !== 'open');
            const row = (q: MyShareQuiz) => (
                <li key={q.quiz_id} className={styles.mineRow}>
                  <div className={styles.mineText}>
                    <a className={styles.mineTitle} href={`/play/${q.code}`} target="_blank" rel="noopener noreferrer">{q.title}</a>
                    <p className={styles.muted}>{t('share_played_count', { n: q.plays })}</p>
                  </div>
                  <div className={styles.mineActions}>
                    <button type="button" className={actions.link} onClick={() => copy(q.code)}>{t('share_copy_link')}</button>
                    {q.status === 'open' && (
                      <button type="button" className={actions.link} onClick={() => { setClosing(q); closeDialog.open(); }}>{t('share_close')}</button>
                    )}
                  </div>
                </li>
            );
            return (
              <>
                {open.length === 0 ? <p className={styles.muted}>{t('mk_none_open')}</p> : (
                  <ul className={styles.mineList}>{(allOpen ? open : open.slice(0, 5)).map(row)}</ul>
                )}
                {!allOpen && open.length > 5 && (
                  <button type="button" className={styles.more} onClick={() => setAllOpen(true)}>{t('sg_show_all', { n: String(open.length) })}</button>
                )}
                {closed.length > 0 && (
                  <details className={styles.closed}>
                    <summary>{t('mk_closed', { n: String(closed.length) })}</summary>
                    <ul className={styles.mineList}>{closed.map(row)}</ul>
                  </details>
                )}
              </>
            );
          })()}
        </section>
        )}
      </div>

      <closeDialog.DialogViewer
        title={t('share_close_title')}
        message={closing ? t('share_close_body', { title: closing.title }) : ''}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => closeDialog.close() },
          {
            text: t('share_close'), variant: 'danger', loading: closeBusy,
            onClick: async () => {
              if (!closing) return;
              setCloseBusy(true);
              await m.close(closing.quiz_id);
              setCloseBusy(false);
              closeDialog.close();
            },
          },
        ]}
        showCancel={false}
        closeOnBackdrop
        historyRoute="share-close"
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
