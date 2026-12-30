'use client';

import { memo, useEffect, useRef, useState, type MouseEvent } from 'react';
import { Avatar } from '@academix-admin/avatar';
import Seal from '@/components/Seal/Seal';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import { BookmarkIcon, CheckIcon, ChevronRightIcon, ChevronUpIcon, CloseIcon, CommentIcon, ForwardIcon, HeartIcon, MoreIcon, PlayIcon, AddIcon, ShieldIcon } from '@/components/Icons/Icons';
import { sealed, short, styleKey, verdict, type FeedCard as Card } from '@/lib/feed/feed-rules';
import { shareDevice } from '@/lib/share/share-service';
import { useFollow } from '@/lib/stacks/feed-stack';
import { useFit } from '@/hooks/useFit';
import Burst from './burst';
import styles from './quiz-feed.module.css';

type Props = {
  card: Card; live: boolean; picked: string | null; combo: number; hint: boolean;
  onAnswer: (c: Card, option: string) => void;
  onToggle: (c: Card, what: 'like' | 'save') => void;
  onShare: (c: Card) => void;
  onOpen: (what: 'why' | 'checked' | 'comments') => void;
  onPlay: (quizId: string) => void;
  onMaker: (c: Card) => void;
  /** Someone with no account: following asks them to sign up, and there is no "why this one" to explain. */
  onVisitorFollow?: (c: Card) => void;
};

/**
 * One question, filling the screen. Once answered (owner, 28 Dec 2026) the answers not chosen fold away, the reason has the room, and
 * the whole quiz it comes from opens up with its full title and Play: one tap starts it, one swipe is the next question.
 * Laid out as people know it from TikTok (owner, 28 Dec): who made it on top of the row of buttons, their mark on the picture and
 * + to follow; no name or topic over the question; the check in a thin line at the foot.
 */
function FeedCard({ card: c, live, picked, combo, hint, onAnswer, onToggle, onShare, onOpen, onPlay, onMaker, onVisitorFollow }: Props) {
  const { t, lang } = useLanguage();
  const q = c.question;
  const words = useFit<HTMLDivElement>(`${q.id}|${picked ?? ''}|${lang}`);
  const hot = hotOf(c.scene);
  const [following, follow] = useFollow(c.maker.id, c.maker.following);
  const [heart, setHeart] = useState<{ x: number; y: number; n: number } | null>(null);
  const [justRight, setJustRight] = useState(false);
  // The + turns to a tick that says so, then leaves; someone already followed has no mark.
  const [justFollowed, setJustFollowed] = useState(false);
  useEffect(() => { if (!justFollowed) return; const gone = setTimeout(() => setJustFollowed(false), 2200); return () => clearTimeout(gone); }, [justFollowed]);
  const name = c.maker.official ? 'Academix' : c.maker.username;
  const tapAt = useRef(0), pickedAt = useRef(0), shownAt = useRef(0);
  useEffect(() => { if (live) shownAt.current = Date.now(); }, [live]);

  const tap = (e: MouseEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('button')) return;
    const now = Date.now();
    if (now - tapAt.current < 320) {
      const r = e.currentTarget.getBoundingClientRect();
      setHeart({ x: e.clientX - r.left, y: e.clientY - r.top, n: now });
      if (!c.liked) onToggle(c, 'like');
    }
    tapAt.current = now;
  };
  const shut = Boolean(picked) && sealed(c), how = styleKey(c.style);
  const said = shut ? { key: 'fd_locked', n: undefined } : picked ? verdict(q, picked) : null;
  const line = said ? null
    : hint ? t('fd_swipe')
    : how ? t(how, { n: String(c.questions) })
    : c.finish !== null ? t('fd_finish', { n: String(c.finish) })
    : c.plays > 0 ? t(c.plays === 1 ? 'fd_plays_one' : 'fd_plays', { n: short(c.plays, lang) }) : t('fd_new');

  return (
    <article className={`${styles.card} ${picked ? styles.done : ''}`} style={{ ['--hot' as string]: hot }} onClick={tap} aria-label={q.body}>
      <div className={styles.pic}><FeedScene scene={c.scene} live={live} flip={q.id.charCodeAt(0) % 2 === 1} /></div>
      {combo > 0 && (
        <div className={styles.combo} role="status">
          <span aria-hidden="true">{[1, 2, 3].map((n) => <i key={n} className={combo >= n ? styles.lit : undefined} />)}</span>
          <b>{t('fd_combo', { n: String(combo) })}</b>
        </div>
      )}
      {justRight && <Burst hot={hot} />}
      {heart && <span key={heart.n} className={styles.heart} style={{ left: heart.x, top: heart.y }} aria-hidden="true"><HeartIcon size={110} /></span>}

      <div className={styles.body}>
        <div className={styles.words} ref={words}>
          <h2 className={`${styles.question} ${q.body.length > 90 ? styles.long : ''}`}>{q.body}</h2>
          <div className={`${styles.answers} ${styles.folds} ${!picked && q.options.every((o) => o.body.length < 15) ? styles.pair : ''}`}>
            {q.options.map((o) => {
              const right = picked && !shut && o.id === q.correct, wrong = !shut && picked === o.id && !right, taken = shut && picked === o.id, gone = Boolean(picked) && !right && !wrong && !taken;
              return (
                <div key={o.id} className={gone ? styles.gone : undefined} aria-hidden={gone || undefined}><div>
                <button type="button" disabled={Boolean(picked)} className={right ? styles.right : wrong ? styles.wrong : taken ? styles.taken : picked ? styles.dim : undefined}
                  onClick={() => { pickedAt.current = Date.now(); shareDevice.keepFirst(c.code, { q: q.id, o: o.id, ms: Date.now() - shownAt.current }, o.body); setJustRight(!sealed(c) && o.id === q.correct); onAnswer(c, o.id); }}>
                  <span>{o.body}</span>
                  {right && <CheckIcon size={22} label={t('fd_is_right')} />}
                  {wrong && <CloseIcon size={22} label={t('fd_is_wrong')} />}
                </button>
                </div></div>
              );
            })}
          </div>
          <Note key={picked ?? ''} line={line} strong={said ? t(said.key, { n: said.n ?? '' }) : null} note={shut ? t('fd_locked_note') : said ? q.note : null} />
          {c.questions > 1 && (
            // The tap that answered may still be bouncing when this opens under it.
            <button type="button" className={styles.playAll} onClick={() => { if (Date.now() - pickedAt.current > 600) onPlay(c.id); }}>
              <span className={styles.full} aria-hidden={!picked || undefined}><b>{c.title}</b></span>
              <span className={styles.act}>{picked && !c.played && <PlayIcon size={22} />}{c.played ? t('fd_your_score') : !picked ? t('fd_play_all', { n: String(c.questions) }) : c.questions === 2 ? t('fd_play_last') : t('fd_play_rest', { n: String(c.questions - 1) })}{(!picked || c.played) && <ChevronRightIcon size={22} />}</span>
            </button>
          )}
          {picked && hint && <p className={styles.onward}><ChevronUpIcon size={20} />{t('fd_swipe')}</p>}
        </div>
        <div className={styles.rail}>
          <div className={styles.face}>
            <button type="button" aria-label={name} onClick={() => onMaker(c)}><Avatar src={c.maker.official ? '/icon-192.png' : c.maker.image} name={c.maker.name} size={46} alt="" /><em><Seal kind={c.maker.seal} size={22} /></em></button>
            {!c.maker.me && (!following || justFollowed) && (
              <button type="button" className={styles.plus} aria-pressed={following} aria-label={`${t(following ? 'qd_following' : 'hp_follow')} ${name}`}
                onClick={() => { if (onVisitorFollow) return onVisitorFollow(c); setJustFollowed(!following); void follow(); }}>
                <i>{following ? <CheckIcon size={16} /> : <AddIcon size={16} />}</i>{following && <b role="status">{t('qd_following')}</b>}
              </button>
            )}
          </div>
          <button type="button" aria-pressed={c.liked} className={c.liked ? styles.liked : undefined} onClick={() => onToggle(c, 'like')}><HeartIcon size={30} label={t('fd_like')} /><span>{c.likes ? short(c.likes, lang) : t('fd_like')}</span></button>
          <button type="button" onClick={() => onOpen('comments')}><CommentIcon size={27} label={t('share_comments_title')} /><span>{short(c.comments, lang)}</span></button>
          <button type="button" aria-pressed={c.saved} className={c.saved ? styles.kept : undefined} onClick={() => onToggle(c, 'save')}><BookmarkIcon size={28} /><span>{t('fd_save')}</span></button>
          <button type="button" onClick={() => onShare(c)}><ForwardIcon size={30} /><span>{t('fd_share')}</span></button>
          {!onVisitorFollow && <button type="button" onClick={() => onOpen('why')}><MoreIcon size={28} /><span>{t('fd_why')}</span></button>}
        </div>
      </div>
      {c.checked && <button type="button" className={styles.strip} onClick={() => onOpen('checked')}><ShieldIcon size={18} /><span>{t('fd_checked')}</span><ChevronRightIcon size={20} /></button>}
    </article>
  );
}
export default memo(FeedCard);

/** Six lines at most, fewer on a short phone; a longer explanation opens with a tap. */
function Note({ line, strong, note }: { line: string | null; strong: string | null; note: string | null }) {
  const [open, setOpen] = useState(false);
  const long = (note?.length ?? 0) > 90;
  return (
    <div className={styles.note} aria-live="polite">
      {strong ? (
        long ? <button type="button" className={open ? undefined : styles.clamp} aria-expanded={open} onClick={() => setOpen(!open)}><b>{strong}</b> {note}</button>
        : <p><b>{strong}</b>{note ? ` ${note}` : ''}</p>
      ) : <p>{line}</p>}
    </div>
  );
}
