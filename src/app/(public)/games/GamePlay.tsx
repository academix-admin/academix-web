'use client';

import { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { ChevronLeftIcon, ForwardIcon, SoundOffIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { useSoundOn } from '@/app/(secondary)/main/quiz-stack/quiz-feed/use-feed-stage';
import { feedSound } from '@/lib/feed/feed-sound';
import { shareLink } from '@/app/(public)/practise/share';
import StoryArt from '@/app/(public)/story/StoryArt';
import story from '@/app/(public)/story/story.module.css';
import { GAMES, art, fullScore, gameDevice, play, said, told, worth, type Game, type Turn } from '@/lib/games/game-rules';
import type { Score } from '@/lib/share/score';
import { tapped } from './GameTiles';
import styles from './games.module.css';

/** Time's up is an answer too: -1. */
const LATE = -1;
type Go = { turns: Turn[]; at: number; clues: number; picked: number | null; points: number; right: number; marks: boolean[] };
const start = (g: Game, first?: string): Go => ({ turns: play(g, gameDevice.read()[g.id]?.seen, first), at: 0, clues: 1, picked: null, points: 0, right: 0, marks: [] });

/** One quick game: ready, one question at a time with its answer told, then the score and a dare. No account; only this device remembers. */
export default function GamePlay({ game: g, first, beat }: { game: Game; first?: string; beat?: Score }) {
  const { t, lang } = useLanguage(), router = useRouter(), toast = useToast(), { userData } = useUserData(), sound = useSoundOn();
  const [go, setGo] = useState<Go | null>(null), [best, setBest] = useState(false), panel = useRef<HTMLDivElement>(null);
  const turn = go?.turns[go.at], over = !!go && !turn, picked = go?.picked ?? null, full = fullScore(g), hit = picked !== null && picked !== LATE && !!turn?.options[picked].right;

  useEffect(() => { [g.at, g.face, g.glad, g.sad].forEach((x) => { new Image().src = art(x); }); }, [g]);
  useEffect(() => {
    feedSound.play(g.beat);
    const hide = () => feedSound.sleep(document.hidden);
    document.addEventListener('visibilitychange', hide);
    return () => { feedSound.hurry(false); feedSound.stop(); document.removeEventListener('visibilitychange', hide); };
  }, [g.beat]);
  // The new question is read out, and the keyboard is with it.
  useEffect(() => { if (go) panel.current?.focus({ preventScroll: true }); }, [go?.at, !go]);

  const choose = (i: number) => {
    if (!go || !turn || go.picked !== null) return;
    const ok = i !== LATE && turn.options[i].right, n = ok ? worth(g, go.clues) : 0;
    if (ok) feedSound.right(go.right + 1); else feedSound.wrong();
    try { navigator.vibrate?.(ok ? 14 : [30, 40, 30]); } catch { /* not allowed */ }
    setGo({ ...go, picked: i, points: go.points + n, right: go.right + Number(ok), marks: [...go.marks, ok] });
  };
  const late = useRef(choose); useEffect(() => { late.current = choose; });
  useEffect(() => {
    if (!turn || picked !== null || !g.seconds) return;
    const end = window.setTimeout(() => late.current(LATE), g.seconds * 1000);
    return () => window.clearTimeout(end);
  }, [turn, picked, g.seconds]);

  const begin = (q?: string) => { feedSound.init(); feedSound.tick(); setBest(false); setGo(start(g, q)); };
  const next = () => {
    if (!go) return;
    feedSound.swipe();
    if (go.at === go.turns.length - 1) { setBest(gameDevice.add(g, go.turns.map((x) => x.round.id), go.points)); if (go.points) feedSound.right(5); }
    setGo({ ...go, at: go.at + 1, clues: 1, picked: null });
  };
  const dare = async () => {
    const r = await shareLink(`/games/${g.id}`, t('gm_share', { n: String(go!.points), total: String(full), game: said(g.title, lang) }), userData?.usersUsername, { n: go!.points, total: full });
    if (r === 'copied') toast.show({ id: 'game-copied', tone: 'success', message: t('share_copied') });
  };
  const another = GAMES[(GAMES.findIndex((x) => x.id === g.id) + 1) % GAMES.length], face = over ? (go!.points * 2 >= full ? g.glad : g.sad) : picked === null ? g.face : hit ? g.glad : g.sad;

  return (
    <main className={story.frame}>
      <article className={story.stage} aria-label={said(g.title, lang)}>
        <header className={story.top}>
          <Link className={story.round} href="/games" onClick={(e) => { if (tapped.here) { e.preventDefault(); router.back(); } }} aria-label={t('gm_all')}><ChevronLeftIcon size={26} /></Link>
          <h1>{said(g.title, lang)}</h1>
          <button type="button" className={story.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>{sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}</button>
        </header>
        <StoryArt at={g.at} who={[face]} />
        <div ref={panel} className={`${story.panel} ${styles.panel}`} key={go ? go.at : 'ready'} tabIndex={-1} aria-live="polite">
          {!go && (
            <>
              <h2 className={styles.ready}>{said(g.title, lang)}</h2>
              <p className={story.last}>{said(g.line, lang)}</p>
              {beat && <p className={story.name}>{t('gm_beat', { n: String(beat.n), total: String(beat.total) })}</p>}
              <button type="button" className={story.big} onClick={() => begin(first)}>{t('gm_play')}</button>
            </>
          )}
          {go && turn && (
            <>
              <p className={styles.where}><span aria-hidden="true">{go.turns.map((x, i) => <i key={x.round.id} data-mark={go.marks[i] === undefined ? (i === go.at ? 'now' : undefined) : go.marks[i] ? 'right' : 'wrong'} />)}</span>{t('gm_where', { n: String(go.at + 1), total: String(go.turns.length) })}</p>
              {g.seconds > 0 && <span className={styles.time} aria-hidden="true"><i data-stop={picked !== null || undefined} style={{ animationDuration: `${g.seconds}s` }} /></span>}
              {turn.round.ask && <h2 className={g.kind === 'pick' && said(turn.round.ask, lang).length > 90 ? styles.long : story.say}>{said(turn.round.ask, lang)}</h2>}
              {turn.round.clues && <ol className={styles.clues}>{turn.round.clues.slice(0, picked === null ? go.clues : 3).map((c, i) => <li key={c.en} data-late={i >= go.clues || undefined}><b>{i + 1}</b>{said(c, lang)}</li>)}</ol>}
              {picked === null && turn.round.clues && go.clues < 3 && <button type="button" className={styles.more} onClick={() => { feedSound.tick(); setGo({ ...go, clues: go.clues + 1 }); }}>{t('gm_clue')}</button>}
              {picked === null ? (
                <div className={`${story.picks} ${styles.picks}`} data-kind={g.kind}>{turn.options.map((o, i) => <button key={o.words.en} type="button" onClick={() => choose(i)}>{said(o.words, lang)}</button>)}</div>
              ) : (
                <div className={styles.told} data-right={hit || undefined}>
                  <h3>{t(hit ? (g.kind === 'clues' ? `gm_right_${worth(g, go.clues)}` : 'gm_right') : picked === LATE ? 'gm_late' : 'gm_wrong')}</h3>
                  <p><b>{told(turn, lang)[0]}</b>{told(turn, lang)[1]}</p>
                  <button type="button" className={story.big} onClick={next}>{t(go.at === go.turns.length - 1 ? 'gm_see' : 'gm_next')}</button>
                </div>
              )}
            </>
          )}
          {over && go && (
            <>
              <h2 className={styles.score}><b>{go.points}</b><span>{t('gm_of', { total: String(full) })}</span></h2>
              <p className={story.last}>{best && go.points < full ? `${t('gm_new_best')} ` : ''}{t(go.points === full ? 'gm_full' : go.points * 2 >= full ? 'gm_good' : 'gm_low')}</p>
              <button type="button" className={story.big} onClick={() => void dare()}><ForwardIcon size={22} />{t('gm_dare')}</button>
              <div className={story.pair}>
                <button type="button" onClick={() => begin()}>{t('gm_again')}</button>
                <Link href={`/games/${another.id}`} replace>{t('gm_another', { name: said(another.title, lang) })}</Link>
                <Link href={userData ? '/main?group=quiz-stack' : '/play'}>{t('gm_more')}</Link>
              </div>
            </>
          )}
        </div>
      </article>
    </main>
  );
}
