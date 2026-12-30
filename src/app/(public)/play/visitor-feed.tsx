'use client';

import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import DialogCancel from '@/components/DialogCancel';
import KeyboardSafeFrame from '@/components/KeyboardSafeFrame/KeyboardSafeFrame';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import { BookmarkIcon, CheckCircleIcon, ChevronDownIcon, ChevronUpIcon, HeartIcon, PersonAddIcon, SoundOffIcon, SoundOnIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { feedDevice, feedService, type FeedWant } from '@/lib/feed/feed-service';
import { feedSound } from '@/lib/feed/feed-sound';
import { sendQuiz } from '@/lib/feed/feed-share';
import { useShareAddress } from '@/lib/share/share-address';
import { withQuestion } from '@/lib/share/score';
import { SKIP_MS, needsMore, sealed, visitorItems, type FeedCard as Card } from '@/lib/feed/feed-rules';
import type { PublicFeed } from '@/lib/feed/public-feed';
import { usePublicFeed } from '@/lib/stacks/public-feed-stack';
import { settle as holdTap } from '@/lib/settle';
import FeedCard from '@/app/(secondary)/main/quiz-stack/quiz-feed/feed-card';
import { CheckedSheet, CommentsSheet } from '@/app/(secondary)/main/quiz-stack/quiz-feed/feed-sheets';
import { shareDevice } from '@/lib/share/share-service';
import { answered, useFeedStage, useNear, useSoundOn, useWide } from '@/app/(secondary)/main/quiz-stack/quiz-feed/use-feed-stage';
import { useEarlyTap } from '@/hooks/useEarlyTap';
import { End } from '@/app/(secondary)/main/quiz-stack/quiz-feed/quiz-feed';
import feed from '@/app/(secondary)/main/quiz-stack/quiz-feed/quiz-feed.module.css';
import { STORIES } from '@/lib/story/story-rules';
import StoryCard from '../story/StoryCard';
import styles from './visitor-feed.module.css';
import { quizMarked } from '@/lib/stacks/effects';

type Ask = { do: FeedWant['do'] | 'maker'; card: Card };
/** The quiz someone was sent: its own screen, in front of the feed. `locked`: they are playing it, so nothing scrolls. */
export type Lead = { code: string; scene: string; beat: string; locked: boolean; draw: (live: boolean, next: () => void) => ReactNode; onHere: (here: boolean) => void };

/**
 * The quiz feed with no account (owner, 26 Dec 2026: "how TikTok allows you to watch without an account"). Answers, sound, sharing
 * and reading comments work for anyone; a like, a save, a follow or a comment asks for an account and is remembered for after.
 * `sent`: the question a friend shared; it comes first even when this phone has answered it before.
 */
export default function VisitorFeed({ first, place, lead, sent }: { first: Record<string, PublicFeed | null>; place: string; lead?: Lead; sent?: string }) {
  const { t, lang } = useLanguage();
  const router = useRouter();
  const toast = useToast();
  const { userData } = useUserData();
  const member = Boolean(userData?.usersId);
  const { feed: f, load, answer, patch, ready } = usePublicFeed(lang, place, first[lang] ?? first.en, sent);
  const items = useMemo(() => visitorItems(f.cards, Boolean(lead), member, STORIES.length), [f.cards, Boolean(lead), member]);
  const [at, setAt] = useState(0);
  const [combo, setCombo] = useState(0);
  const sound = useSoundOn(), wide = useWide();
  const [sheetId, sheet, sheetOpen] = useBottomController();
  const [ask, setAsk] = useState<Ask | null>(null);
  const [show, setShow] = useState<{ what: 'comments' | 'checked'; card: Card } | null>(null);
  const item = items[at], card = item?.kind === 'card' ? item.card : undefined;
  const scene = card?.scene ?? (item?.kind === 'lead' ? lead!.scene : 'world');

  const itemsRef = useRef(items); itemsRef.current = items;
  const fRef = useRef(f); fRef.current = f;
  const goTo = useCallback((n: number) => {
    if (n >= 0 && n < itemsRef.current.length) setAt(n);
    if (needsMore(itemsRef.current.length, n) && fRef.current.more && fRef.current.status === 'ready') load();
  }, [load]);
  const { scroller, step } = useFeedStage({ visible: true, at, list: items.length, front: `${items.length > 0}`, beat: card?.beat ?? (item?.kind === 'lead' ? lead!.beat : undefined), combo, goTo });

  const picked = useRef(f.picked); picked.current = f.picked;
  const onAnswer = useCallback((c: Card, option: string) => {
    if (picked.current[c.question.id]) return;
    const right = option === c.question.correct, n = right ? combo + 1 : 0;
    answer(c, option);
    if (sealed(c)) { feedSound.tick(); return; }
    setCombo(n);
    answered(right, n);
  }, [answer, combo]);
  const askFor = useCallback((what: Ask['do'], c: Card) => {
    if (what !== 'maker') feedDevice.want({ quiz: c.id, do: what });
    setShow(null); setAsk({ do: what, card: c }); sheet.open();
  }, [sheet]);
  const onToggle = useCallback(async (c: Card, what: 'like' | 'save') => {
    if (!member) { askFor(what, c); return; }
    const field = what === 'like' ? 'liked' : 'saved', on = !c[field];
    if (on && what === 'like') feedSound.like();
    if (!(await holdTap(`${what}:${c.id}`, !on, on, (v) => quizMarked(c, what, v), async (v) => ((await feedService.mark(c.id, what, v)).ok ? v : null)))) toast.show({ id: 'fd-mark', tone: 'error', message: t('fd_not_saved') });
  }, [member, askFor, toast, t]);
  const onShare = useCallback(async (c: Card) => {
    const r = await sendQuiz({ code: c.code, words: c.question.body, username: userData?.usersUsername, question: c.question.id });
    if (r === 'copied') toast.show({ id: 'fd-copied', tone: 'success', message: t('share_copied') });
    if (r && member) void feedService.mark(c.id, 'share');
  }, [toast, t, member, userData?.usersUsername]);
  const cardRef = useRef(card); cardRef.current = card;
  const onOpen = useCallback((what: 'why' | 'checked' | 'comments') => {
    if (what === 'why' || !cardRef.current) return;
    setAsk(null); setShow({ what, card: cardRef.current }); sheet.open();
  }, [sheet]);
  const onPlay = useCallback((quizId: string) => { const c = fRef.current.cards.find((x) => x.id === quizId); if (c) { shareDevice.go(c.code); router.push(`/play/${c.code}?go=1`); } }, [router]);
  const onMaker = useCallback((c: Card) => (member ? router.push('/main') : askFor('maker', c)), [member, router, askFor]);
  const onVisitorFollow = useCallback((c: Card) => askFor('follow', c), [askFor]);
  useEffect(() => { router.prefetch('/signup'); }, [router]);
  useEarlyTap();
  const onLead = item?.kind === 'lead';
  useEffect(() => { lead?.onHere(onLead); }, [onLead]);

  // Each quiz has its own address, in the bar and in what the browser's own Share sends. A screen between quizzes keeps the last one's.
  const here = card ? withQuestion(`/play/${card.code}`, card.question.id) : onLead ? `/play/${lead!.code}` : null, lastHere = useRef<string | null>(lead ? here : null);
  if (here && (at > 0 || lead || sent || lastHere.current)) lastHere.current = here;
  useShareAddress(lastHere.current, { username: userData?.usersUsername, bar: true });

  // Swiped away at a glance: less of that subject on this phone.
  useEffect(() => {
    if (!card) return;
    const since = Date.now();
    return () => { const spent = Date.now() - since; if (spent > 150 && spent < SKIP_MS && !picked.current[card.question.id]) feedDevice.addTaste(card.subject, -0.6); };
  }, [card?.question.id]);

  const near = useNear(at, items.map((x) => (x.kind === 'card' ? x.card.scene : 'nigeria')));
  const total = Object.keys(f.picked).length;
  const right = f.cards.filter((c) => f.picked[c.question.id] === c.question.correct).length;
  const waiting = f.status === 'loading' || (f.status === 'ready' && f.more);
  const last = f.status === 'failed' ? <End title={t('fd_failed')} body={t('fd_failed_body')}><button type="button" className={actions.primary} onClick={load}>{t('try_again')}</button></End>
    : waiting ? <div className={feed.wait} role="status" aria-label={t('loading')}><i /><i /><i /></div>
    : <End title={t('fd_seen_all')} body={t('fd_seen_all_body')}>
        <Link className={actions.primary} href={member ? '/main' : '/signup'}>{t(member ? 'pf_open' : 'sign_up')}</Link>
        <Link className={`${feed.quiet} ${styles.plainLink}`} href="/practise">{t('pf_practise')}</Link>
        {!member && <Link className={`${feed.quiet} ${styles.plainLink}`} href="/try/quiz">{t('fd_make')}</Link>}
      </End>;

  return (
    <KeyboardSafeFrame>
    <div className={styles.frame}>
      <div className={feed.root} data-early data-waiting={ready || lead || sent ? undefined : ''}>
        <div className={feed.stage} style={{ ['--hot' as string]: hotOf(scene) }}>
          {!lead?.locked && (
            <div className={feed.top}>
              <button type="button" className={feed.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>
                {sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}
              </button>
              <Link href="/" className={styles.brand}><Image src="/assets/image/academix-logo.png" alt="" width={28} height={28} priority /><b>Academix</b></Link>
              <Link className={styles.join} href={member ? '/main' : '/signup'}>{t(member ? 'pf_open' : 'sign_up')}</Link>
            </div>
          )}
          <div ref={scroller} className={`${feed.scroller} ${lead?.locked ? styles.locked : ''}`} role="feed" aria-label={t('fd_quizzes')} aria-busy={f.status === 'loading'} tabIndex={-1}>
            {items.map((x, i) => (
              <section key={x.kind === 'card' ? x.card.question.id : `${x.kind}-${x.kind === 'lead' ? 0 : x.n}`} data-at={i} className={feed.snap} aria-hidden={i === at ? undefined : true} inert={i !== at}>
                {x.kind === 'lead' ? lead!.draw(i === at, () => step(1))
                  : !near(i) ? null
                  : x.kind === 'story' ? <StoryCard story={STORIES[x.n]} />
                  : x.kind === 'join' ? <Join live={i === at} right={right} total={total} onLater={() => step(1)} />
                  : <FeedCard card={x.card} live={i === at} picked={f.picked[x.card.question.id] ?? null} combo={i === at ? combo : 0} hint={total <= 3}
                      onAnswer={onAnswer} onToggle={onToggle} onShare={onShare} onOpen={onOpen} onPlay={onPlay} onMaker={onMaker} onVisitorFollow={member ? undefined : onVisitorFollow} />}
              </section>
            ))}
            {last && <section className={feed.snap}>{last}</section>}
          </div>
        </div>
        {wide && (
          <aside className={feed.side}>
            <div className={feed.arrows}>
              <button type="button" aria-label={t('fd_previous')} onClick={() => step(-1)} disabled={at === 0 || lead?.locked}><ChevronUpIcon size={26} /></button>
              <button type="button" aria-label={t('fd_next')} onClick={() => step(1)} disabled={lead?.locked}><ChevronDownIcon size={26} /></button>
            </div>
            {!member && <JoinWords right={right} total={total} />}
          </aside>
        )}
      </div>
      <BottomViewer
        id={sheetId} isOpen={sheetOpen} onClose={sheet.close}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '85dvh' }}
        closeThreshold={0.2} zIndex={1000}
      >
        {sheetOpen && ask ? <AskSheet ask={ask} /> : sheetOpen && show ? (show.what === 'checked' ? <CheckedSheet card={show.card} /> : <CommentsSheet card={show.card} />) : null}
      </BottomViewer>
    </div>
    </KeyboardSafeFrame>
  );
}

const PERKS = ['pf_join_score', 'pf_join_live', 'pf_join_make'];
/** What an account adds, and the two ways in. */
function JoinWords({ right, total }: { right: number; total: number }) {
  const { t } = useLanguage();
  return (
    <div className={styles.words}>
      <h2>{total > 0 ? t('pf_join_title', { n: String(right), total: String(total) }) : t('pf_join_none')}</h2>
      <p>{t('pf_join_body')}</p>
      <ul>{PERKS.map((k) => <li key={k}><CheckCircleIcon size={22} />{t(k)}</li>)}</ul>
      <Link className={actions.primary} href="/signup">{t('sign_up')}</Link>
      <Link className={styles.quietLink} href="/login">{t('pf_have')}</Link>
    </div>
  );
}
function Join({ live, right, total, onLater }: { live: boolean; right: number; total: number; onLater: () => void }) {
  const { t } = useLanguage();
  return (
    <article className={feed.card} style={{ ['--hot' as string]: hotOf('nigeria') }}>
      <div className={feed.pic}><FeedScene scene="nigeria" live={live} /></div>
      <div className={`${feed.body} ${feed.solo} ${styles.onPicture}`}>
        <JoinWords right={right} total={total} />
        <button type="button" className={feed.quiet} onClick={onLater}>{t('pf_join_later')}</button>
      </div>
    </article>
  );
}

const ICONS = { like: HeartIcon, save: BookmarkIcon, follow: PersonAddIcon, maker: PersonAddIcon };
function AskSheet({ ask }: { ask: Ask }) {
  const { t } = useLanguage();
  const Icon = ICONS[ask.do];
  return (
    <div className={`${feed.sheet} ${styles.ask}`}>
      <span className={styles.askIcon} data-do={ask.do}><Icon size={34} /></span>
      <h2>{t(`pf_ask_${ask.do}`, { name: ask.card.maker.official ? 'Academix' : ask.card.maker.username })}</h2>
      <p>{t('pf_ask_body')}</p>
      <Link className={actions.primary} href="/signup">{t('sign_up')}</Link>
      <Link className={actions.secondary} href="/login">{t('pf_have')}</Link>
    </div>
  );
}
