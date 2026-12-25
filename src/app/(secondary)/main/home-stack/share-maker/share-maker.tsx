'use client';

import { useState } from 'react';
import { useToast } from '@academix-admin/toast';
import { useNav, useNavTitle, usePageLifecycle, Scaffold } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { CheckCircleIcon } from '@/components/Icons/Icons';
import cols from '@/styles/page-columns.module.css';
import actions from '@/styles/actions.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import { SHARE_MAX_QUESTIONS, SHARE_MIN_OPTIONS, SHARE_MIN_QUESTIONS, SHARE_SECONDS, shareText } from '@/lib/share/share-rules';
import { quizUrl, type MyShareQuiz } from '@/lib/share/share-service';
import { ShareRewardForm } from '@/lib/share/share-reward';
import { useShareMakerModel } from './useShareMakerModel';
import { useUserData } from '@/lib/stacks/user-stack';
import { useFeedIntent, useFeedTopics } from '@/lib/stacks/feed-stack';
import { FeedDressing, FeedLook } from './feed-dressing';
import styles from './share-maker.module.css';

const IDEAS = ['share_prompt_1', 'share_prompt_2', 'share_prompt_3', 'share_prompt_4', 'share_prompt_5', 'share_prompt_6', 'share_prompt_7', 'share_prompt_8', 'share_prompt_9', 'share_prompt_10'];

/**
 * Make a quiz about yourself (share loop S3). ONE box, as store-manager's till and Take payment: the
 * box asks for a question, then each choice (Enter after each), and the card above it fills in; the
 * right answer is a tap on its chip; Done adds it to the list. Idea chips start a question in one
 * tap. "Change title" turns the same box into the title. Then Try it first, and Publish.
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

  const chips = { root: styles.chipsRoot, label: styles.label, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };
  const b = m.building;
  const hasBuilding = Boolean(b.body.trim()) || b.options.length > 0;
  const used = new Set([...m.draft.questions.map((q) => q.body.trim()), b.body.trim()]);
  const min = feed ? 1 : SHARE_MIN_QUESTIONS;
  const ideas = feed ? [] : IDEAS.map((k) => t(k)).filter((idea) => !used.has(idea)).slice(0, 4);
  const count = m.draft.questions.length;

  const boxLabel = m.mode === 'title' ? t('share_title_label')
    : m.mode === 'note' ? t('fd_note_label')
    : m.step === 'question' ? t('share_box_question')
    : m.step === 'choice' ? t('share_box_choice', { n: b.options.length + 1 })
    : t('share_box_full');

  // The quiz's name, its time per question, how many so far. In the feed it comes last: none of it is needed to post.
  const titleCard = (
    <div className={styles.titleCard}>
      <div className={styles.titleRow}>
        <h2 className={styles.quizTitle}>{m.draft.title || t('fd_title_auto')}</h2>
        {m.mode !== 'title' && <button type="button" className={actions.link} onClick={() => { m.changeTitle(); if (feed) document.getElementById('share-box')?.focus(); }}>{t('share_change_title')}</button>}
      </div>
      <ChoiceChips<number>
        label={t('share_seconds_label')}
        options={SHARE_SECONDS.map((s) => ({ value: s, label: t('share_seconds_each', { s }) }))}
        value={m.draft.seconds}
        onChange={m.setSeconds}
        classNames={chips}
      />
      <div className={styles.progress} aria-hidden="true">
        <i style={{ width: `${Math.min(100, (count / min) * 100)}%` }} className={count >= min ? styles.progressDone : undefined} />
      </div>
      <p className={styles.countLine}>{t(feed ? 'fd_count_line' : 'share_count_line', { n: count, min, max: SHARE_MAX_QUESTIONS })}</p>
    </div>
  );

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<div className={cols.appBar}><Header title={title} theme={theme} onBack={() => nav.pop()} position="static" /></div>}
    >
      <div className={styles.content}>
        {groupId ? (
          <p className={styles.forGroup}>{t('sg_making_for', { name: groupName ?? '' })}</p>
        ) : (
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
              <a className={actions.link} href={`/q/${m.made.code}`} target="_blank" rel="noopener noreferrer">{t(feed ? 'fd_open_page' : 'share_open_quiz')}</a>
              <button type="button" className={actions.link} onClick={m.startAnother}>{t('share_make_another')}</button>
            </div>
          </section>
        ) : (
          <section className={styles.composer} aria-label={title}>
            {feed && <FeedLook text={b.body || m.draft.questions[0]?.body || t('fd_look_hint')} scene={m.dress.scene} />}
            {!feed && titleCard}
            {!groupId && !feed && (
              <button type="button" className={styles.groupLine} onClick={() => nav.push('share_groups')}>{t('mk_group_line')}</button>
            )}
            {count > 0 && (
              <ol className={styles.list}>
                {m.draft.questions.map((q, i) => (
                  <li key={`${i}-${q.body}`} className={styles.card}>
                    <div className={styles.cardTop}>
                      <p className={styles.cardQ}><span className={styles.num}>{i + 1}</span>{q.body}</p>
                      <div className={styles.cardTools}>
                        <button type="button" className={actions.link} onClick={() => m.editQuestion(i)}>{t('share_edit')}</button>
                        <button type="button" className={actions.link} onClick={() => m.removeQuestion(i)}>{t('share_remove')}</button>
                      </div>
                    </div>
                    <ul className={styles.cardChoices}>
                      {q.options.map((o, oi) => (
                        <li key={oi} className={o.correct ? styles.rightChoice : undefined}>
                          {o.correct && <CheckCircleIcon size={16} aria-hidden="true" />}
                          <span>{o.body}</span>
                        </li>
                      ))}
                    </ul>
                  </li>
                ))}
              </ol>
            )}

            {hasBuilding && m.mode !== 'title' && (
              <div className={`${styles.card} ${styles.building}`} aria-live="polite">
                <p className={styles.cardQ}><span className={styles.num}>{(m.editingAt ?? count) + 1}</span>{b.body || '…'}</p>
                {b.options.length > 0 && (
                  <ChoiceChips<number>
                    label={b.options.length >= SHARE_MIN_OPTIONS ? t('share_tap_right') : t('share_add_two')}
                    options={b.options.map((o, i) => ({ value: i, label: o }))}
                    value={b.right}
                    onChange={m.markRight}
                    classNames={chips}
                  />
                )}
                {feed && b.note && <p className={styles.muted}>{b.note}</p>}
                <div className={styles.cardActions}>
                  {feed && m.buildingReady && m.mode === 'build' && (
                    <button type="button" className={actions.link} onClick={m.startNote}>{t(b.note ? 'fd_note_edit' : 'fd_note_add')}</button>
                  )}
                  {b.options.length > 0 && (
                    <button type="button" className={actions.link} onClick={() => m.removeChoice(b.options.length - 1)}>{t('share_remove_last')}</button>
                  )}
                  <button type="button" className={actions.link} onClick={m.cancelBuilding}>{t('cancel_text')}</button>
                  <button type="button" className={`${actions.primary} ${styles.done}`} disabled={!m.buildingReady} onClick={m.addQuestion}>{t('share_done')}</button>
                </div>
              </div>
            )}

            {m.mode === 'build' && m.step === 'question' && !hasBuilding && m.canAdd && ideas.length > 0 && (
              <div className={styles.ideas}>
                <p className={styles.label}>{t('share_ideas')}</p>
                <div className={styles.chips}>
                  {ideas.map((idea) => (
                    <button key={idea} type="button" className={styles.chip} onClick={() => m.startFromIdea(idea)}>{idea}</button>
                  ))}
                </div>
              </div>
            )}

            {(m.canAdd || m.mode !== 'build') && (
              <form className={styles.box} onSubmit={(e) => { e.preventDefault(); m.submitBox(); }}>
                <TextInput
                  id="share-box"
                  name="share-box"
                  label={boxLabel}
                  hint={m.mode === 'title' ? t('share_title_label') : m.mode === 'note' ? t('fd_note_hint') : m.step === 'question' ? t(feed ? 'fd_box_hint' : 'share_box_question_hint') : t('share_box_choice_hint')}
                  value={m.text}
                  onChange={(v) => m.setText(v)}
                  maxLength={m.mode === 'title' ? 80 : m.mode === 'note' ? 240 : m.step === 'question' ? 160 : 80}
                  disabled={m.mode === 'build' && m.step === 'full'}
                  inputProps={{ enterKeyHint: m.mode === 'build' ? 'next' : 'done' }}
                  suffix={
                    <button type="submit" className={authStyles.fieldAction} disabled={!m.text.trim()}>
                      {m.mode === 'build' ? t('share_add') : t('share_save_title')}
                    </button>
                  }
                  classNames={authFieldClasses('default')}
                />
                {m.mode !== 'build' && (
                  <button type="button" className={`${actions.link} ${styles.boxCancel}`} onClick={m.cancelTitle}>{t('cancel_text')}</button>
                )}
              </form>
            )}

            {feed && <FeedDressing topics={topics.topics} dress={m.dress} onTopic={m.setTopic} onScene={m.setScene} onBeat={m.setBeat} />}
            {feed && titleCard}

            {m.error && <p className={styles.error} role="alert">{t(m.error)}</p>}
            {!m.error && m.problem && count > 0 && <p className={styles.hint}>{t(m.problem)}</p>}
            {feed && <p className={styles.hint}>{t('fd_make_yours')}</p>}
            <div className={feed ? styles.row1 : styles.row2}>
              {!feed && <button type="button" className={actions.secondary} disabled={!!m.problem || m.busy} onClick={() => nav.push('share_preview')}>{t('share_try_first')}</button>}
              <button type="button" className={actions.primary} disabled={!!m.problem || m.busy} onClick={() => { void m.publish(); }}>
                {m.busy ? <span className={actions.spinner} aria-hidden="true" /> : t(feed ? 'fd_post' : 'share_publish')}
              </button>
            </div>
          </section>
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
                    <a className={styles.mineTitle} href={`/q/${q.code}`} target="_blank" rel="noopener noreferrer">{q.title}</a>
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
