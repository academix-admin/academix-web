'use client';

import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import { useAtom } from '@academix-admin/state-stack';
import { useIsActiveStack, useIsTop, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import DialogCancel from '@/components/DialogCancel';
import ErrorView from '@/components/ErrorView/ErrorView';
import FeedQuizRow from '@/components/FeedQuizRow/FeedQuizRow';
import { hotOf } from '@/components/FeedScene/FeedScene';
import { AddIcon, ChevronDownIcon, ChevronUpIcon, FindIcon, SoundOffIcon, SoundOnIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { feedDevice, feedService } from '@/lib/feed/feed-service';
import { settle as holdTap } from '@/lib/settle';
import { feedSound } from '@/lib/feed/feed-sound';
import { SKIP_MS, type FeedCard as Card, type FeedMode } from '@/lib/feed/feed-rules';
import { useFeed, useFeedIntent, useFeedSearch, type QuizTab } from '@/lib/stacks/feed-stack';
import { sendQuiz } from '@/lib/feed/feed-share';
import ActiveQuizTopic from '../quiz-page/active-quiz-topic/active-quiz-topic';
import QuizTabs from './quiz-tabs';
import FeedCard from './feed-card';
import { answered, useFeedStage, useSoundOn, useWide } from './use-feed-stage';
import { CheckedSheet, CommentsSheet, ReportSheet, WhySheet } from './feed-sheets';
import styles from './quiz-feed.module.css';

/**
 * The Quiz tab's feed (ACADEMIX_PLAN Part XI): one question a screen, answered in place, with a moving picture and a beat. No
 * video. Nothing here waits on the network: the answer comes with the card and is told to the server in the background. Only the
 * card in view moves; only its neighbours are drawn. The game you are in stays reachable at the top.
 */
export default function QuizFeed({ mode, onTab, onPick }: { mode: FeedMode; onTab: (tab: QuizTab) => void; onPick: () => void }) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  const { userData } = useUserData();
  const usersId = userData?.usersId;
  const { feed, load, note, flush, goTo, answer, patch, drop } = useFeed(usersId, lang, mode);
  const [first, setFirst] = useFeedIntent();
  const [combo, setCombo] = useAtom<number>('quiz-feed-combo', 0);
  const sound = useSoundOn();
  const [sheetId, sheet, sheetOpen] = useBottomController();
  const [kind, setKind] = useState<'why' | 'report' | 'checked' | 'comments'>('why');
  const wide = useWide();
  const onTop = useIsTop();
  const onTab_ = useIsActiveStack();
  const visible = onTop && onTab_;
  const visibleRef = useRef(visible);
  visibleRef.current = visible;
  const atRef = useRef(feed.at);
  atRef.current = feed.at;
  const pickedRef = useRef(feed.picked);
  pickedRef.current = feed.picked;
  const card: Card | undefined = feed.cards[feed.at];

  // First visit, or a quiz someone asked to see here.
  useEffect(() => {
    if (!usersId) return;
    if (first) { setFirst(null); load({ first }); return; }
    if (feed.cards.length > 0 || feed.ended) return;
    // They signed up from a quiz: it opens here, with the like or save they reached for.
    const want = feedDevice.takeWant();
    if (want && want.do !== 'follow') void feedService.mark(want.quiz, want.do);
    load(want ? { first: want.quiz } : {});
  }, [usersId, first, mode]);
  // Following was empty, or everything had been seen: look again when they come back.
  usePageLifecycle(nav, {
    onResume: () => { if (atRef.current >= feed.cards.length - 1 && feed.status !== 'loading') load({ fresh: feed.cards.length === 0 }); },
    onPause: flush,
  }, [feed.cards.length, feed.status, load, flush]);

  const { scroller, step } = useFeedStage({ visible, at: feed.at, list: feed.cards, front: feed.cards[0]?.question.id, beat: card?.beat, combo, goTo, onHide: flush });

  // ---- what they thought of it: gone in a blink, or read
  const cardId = card?.question.id;
  useEffect(() => {
    if (!visible || !cardId) return;
    const since = Date.now();
    return () => {
      const spent = Date.now() - since;
      if (spent < 150 || pickedRef.current[cardId]) return;
      note({ q: cardId, k: visibleRef.current && spent < SKIP_MS ? 'skip' : 'show' });
    };
  }, [visible, cardId, note]);

  // ---- what a card can do
  const onAnswer = useCallback((c: Card, option: string) => {
    if (pickedRef.current[c.question.id]) return;
    const right = option === c.question.correct;
    const n = right ? combo + 1 : 0;
    answer(c, option);
    setCombo(n);
    answered(right, n);
  }, [answer, combo, setCombo]);

  const same = (id: string) => (c: Card) => c.id === id;
  const toggle = useCallback(async (c: Card, what: 'like' | 'save') => {
    const field = what === 'like' ? 'liked' : 'saved', on = !c[field];
    const turn = (x: Card, to: boolean): Card => (x[field] === to ? x : { ...x, [field]: to, ...(what === 'like' ? { likes: Math.max(0, x.likes + (to ? 1 : -1)) } : {}) });
    if (on) { if (what === 'like') feedSound.like(); else toast.show({ id: 'fd-saved', tone: 'success', message: t('fd_saved') }); }
    const held = await holdTap(`${what}:${c.id}`, !on, on, (v) => patch(same(c.id), (x) => turn(x, v)), async (v) => ((await feedService.mark(c.id, what, v)).ok ? v : null));
    if (!held) toast.show({ id: 'fd-mark', tone: 'error', message: t('fd_not_saved') });
  }, [patch, toast, t]);
  const share = useCallback(async (c: Card) => {
    const r = await sendQuiz({ code: c.code, words: c.question.body, username: userData?.usersUsername });
    if (r === 'copied') toast.show({ id: 'fd-copied', tone: 'success', message: t('share_copied') });
    if (r) void feedService.mark(c.id, 'share');
  }, [toast, t, userData?.usersUsername]);
  const open = useCallback((what: typeof kind) => { setKind(what); sheet.open(); }, [sheet]);
  const leave = useCallback(async (c: Card, why: 'hide' | 'report', words: string | null = null) => {
    sheet.close();
    drop(c.id);
    step(1);
    toast.show({ id: 'fd-less', tone: 'success', message: t(why === 'hide' ? 'fd_less_done' : 'fd_report_done') });
    if (!(await feedService.mark(c.id, why, true, words)).ok) toast.show({ id: 'fd-less', tone: 'error', message: t('fd_not_saved') });
  }, [sheet, toast, t, drop, step]);

  const play = useCallback((quizId: string) => nav.push('feed_play', { quizId }), [nav]);
  const maker = useCallback((c: Card) => nav.push('host_page', { hostId: c.maker.id }), [nav]);
  const handlers = { onAnswer, onToggle: toggle, onShare: share, onOpen: open, onPlay: play, onMaker: maker };

  // ---- the screen after the last card
  let last: ReactNode = null;
  if (feed.status === 'failed') last = <End title={t('fd_failed')} body={t('fd_failed_body')}><button type="button" className={actions.primary} onClick={() => load()}>{t('try_again')}</button></End>;
  else if (feed.status === 'loading') last = <div className={styles.wait} role="status" aria-label={t('loading')}><i /><i /><i /></div>;
  else if (feed.ended && mode === 'following') last = (
    <End title={t(feed.following ? 'fd_caught_up' : 'fd_follow_first')} body={t(feed.following ? 'fd_caught_up_body' : 'fd_follow_first_body')}>
      <button type="button" className={actions.primary} onClick={() => nav.push('feed_search')}>{t('fd_find_people')}</button>
      <button type="button" className={styles.quiet} onClick={() => onTab('you')}>{t('fd_tab_you')}</button>
    </End>);
  else if (feed.ended) last = (
    <End title={t(feed.cards.length ? 'fd_seen_all' : 'fd_none_yet')} body={t(feed.cards.length ? 'fd_seen_all_body' : 'fd_none_yet_body')}>
      <button type="button" className={actions.primary} onClick={() => nav.push('feed_make')}>{t('fd_make')}</button>
      <button type="button" className={styles.quiet} onClick={() => onTab('games')}>{t('fd_tab_games')}</button>
    </End>);

  return (
    <div className={styles.root}>
      <div className={styles.stage} style={{ ['--hot' as string]: hotOf(card?.scene ?? 'world') }}>
        <div className={styles.top}>
          <button type="button" className={styles.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>
            {sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}
          </button>
          <QuizTabs value={mode} onChange={onTab} over />
          <button type="button" className={styles.round} aria-label={t('fd_make')} onClick={() => nav.push('feed_make')}><AddIcon size={26} /></button>
          <button type="button" className={styles.round} aria-label={t('fd_search')} onClick={() => nav.push('feed_search')}><FindIcon size={24} /></button>
        </div>
        <div className={styles.game}><ActiveQuizTopic compact /></div>
        <div ref={scroller} className={styles.scroller} role="feed" aria-label={t('page_title_quiz')} aria-busy={feed.status === 'loading'} tabIndex={-1}>
          {feed.cards.map((c, i) => (
            <section key={c.question.id} data-at={i} className={styles.snap} aria-hidden={i === feed.at ? undefined : true} inert={i !== feed.at}>
              {Math.abs(i - feed.at) <= 1 && (
                <FeedCard card={c} live={visible && i === feed.at} picked={feed.picked[c.question.id] ?? null} combo={i === feed.at ? combo : 0} hint={i === 0 && Object.keys(feed.picked).length === 0} {...handlers} />
              )}
            </section>
          ))}
          {last && <section className={styles.snap}>{last}</section>}
        </div>
      </div>
      {wide && (
        <aside className={styles.side}>
          <div className={styles.arrows}>
            <button type="button" aria-label={t('fd_previous')} onClick={() => step(-1)} disabled={feed.at === 0}><ChevronUpIcon size={26} /></button>
            <button type="button" aria-label={t('fd_next')} onClick={() => step(1)}><ChevronDownIcon size={26} /></button>
          </div>
          <Rising onOpen={play} />
          <button type="button" className={styles.sideLink} onClick={onPick}>{t('fd_change_likes')}</button>
        </aside>
      )}
      <BottomViewer
        historyRoute="feed-sheet" id={sheetId} isOpen={sheetOpen} onClose={sheet.close}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '85dvh' }}
        closeThreshold={0.2} zIndex={1000}
      >
        {card && sheetOpen && (
          kind === 'checked' ? <CheckedSheet card={card} />
          : kind === 'comments' ? <CommentsSheet card={card} />
          : kind === 'report' ? <ReportSheet onSend={(words) => void leave(card, 'report', words)} />
          : <WhySheet card={card} onLess={() => void leave(card, 'hide')} onReport={() => setKind('report')} onLikes={() => { sheet.close(); onPick(); }} />
        )}
      </BottomViewer>
    </div>
  );
}

export function End({ title, body, children }: { title: string; body: string; children: ReactNode }) {
  return <div className={styles.end}><h2>{title}</h2><p>{body}</p><div>{children}</div></div>;
}

/** A wide screen has room beside the card: what people are playing now. */
function Rising({ onOpen }: { onOpen: (quizId: string) => void }) {
  const { t, lang } = useLanguage();
  const { found, reload } = useFeedSearch(lang, '');
  const rows = found.data?.quizzes.slice(0, 6) ?? [];
  if (found.state === 'failed') return <ErrorView text={t('cf_load_failed')} buttonText={t('try_again')} onButtonClick={reload} />;
  if (!rows.length) return null;
  return (
    <section aria-labelledby="fd-rising">
      <h2 id="fd-rising" className={styles.sideTitle}>{t('fd_rising')}</h2>
      {rows.map((q) => <FeedQuizRow key={q.id} quiz={q} onOpen={() => onOpen(q.id)} />)}
    </section>
  );
}
