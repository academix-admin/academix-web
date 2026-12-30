'use client';

import { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { useDemandState } from '@academix-admin/state-stack';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ChevronLeftIcon, ForwardIcon, SoundOffIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { useSoundOn } from '@/app/(secondary)/main/quiz-stack/quiz-feed/use-feed-stage';
import { feedSound } from '@/lib/feed/feed-sound';
import { shareLink } from '@/app/(public)/practise/share';
import { NAMES, STORIES, endingsOf, lastChoice, nextArt, rarity, said, storyDevice, type Pick, type Story } from '@/lib/story/story-rules';
import StoryArt from './StoryArt';
import styles from './story.module.css';

/** A tap is seen before the scene changes; a right or wrong answer long enough to read. */
const SEEN_MS = 260, MARK_MS = 850;

/** One story, played scene by scene. No account, nothing saved but which endings this device has found. */
export default function StoryPlay({ story: s }: { story: Story }) {
  const { t, lang } = useLanguage();
  const toast = useToast();
  const { userData } = useUserData();
  const [path, setPath] = useState<string[]>([s.start]);
  const [tapped, setTapped] = useState<Pick | null>(null);
  const [found, setFound] = useState<string[]>([]);
  const sound = useSoundOn(), wait = useRef(0), panel = useRef<HTMLDivElement>(null);
  const id = path[path.length - 1], scene = s.scenes[id], all = endingsOf(s);

  useEffect(() => { setFound(storyDevice.read()[s.id] ?? []); }, [s.id]);
  useEffect(() => { nextArt(s, id).forEach((src) => { new Image().src = src; }); }, [s, id]);
  // The next scene's words are read out, and the keyboard stays with them.
  useEffect(() => { if (path.length > 1) panel.current?.focus({ preventScroll: true }); }, [path.length]);
  useEffect(() => {
    feedSound.play('words');
    const hide = () => feedSound.sleep(document.hidden);
    document.addEventListener('visibilitychange', hide);
    return () => { window.clearTimeout(wait.current); feedSound.stop(); document.removeEventListener('visibilitychange', hide); };
  }, []);

  // How many ended here: counted once for each new ending on a device, and only a number comes back.
  const [share, ask] = useDemandState<{ n: number; all: number } | null>(null, { key: `story-end:${s.id}:${scene.end ? id : ''}`, scope: 'public_flow', persist: false, deps: [s.id, id] });
  useEffect(() => {
    if (!scene.end) return;
    const fresh = storyDevice.add(s.id, id);
    setFound((f) => (f.includes(id) ? f : [...f, id]));
    feedSound.right(5);
    ask(async ({ set }) => {
      const { data } = await supabaseBrowser.rpc('story_ended', { p_story: s.id, p_ending: id, p_new: fresh });
      if (data?.status === 'Story.ok') set({ n: data.n, all: data.all });
    });
  }, [s.id, id]);

  const pick = (p: Pick) => {
    if (tapped) return;
    feedSound.init();
    setTapped(p);
    if (p.mark === 'right') feedSound.right(1); else if (p.mark === 'wrong') feedSound.wrong(); else feedSound.tick();
    try { navigator.vibrate?.(p.mark === 'wrong' ? [30, 40, 30] : 14); } catch { /* not allowed */ }
    wait.current = window.setTimeout(() => { setTapped(null); setPath((x) => [...x, p.to]); }, p.mark ? MARK_MS : SEEN_MS);
  };
  const back = lastChoice(s, path), rare = share && rarity(share.n, share.all);
  const send = async () => {
    const r = await shareLink(`/story/${s.id}?e=${id}`, t('st_share_words', { end: said(scene.end!, lang) }), userData?.usersUsername);
    if (r === 'copied') toast.show({ id: 'story-copied', tone: 'success', message: t('share_copied') });
  };
  const next = STORIES[(STORIES.indexOf(STORIES.find((x) => x.id === s.id)!) + 1) % STORIES.length];

  return (
    <main className={styles.frame}>
      <article className={styles.stage} aria-label={said(s.title, lang)}>
        <header className={styles.top}>
          <Link className={styles.round} href="/story" aria-label={t('st_all')}><ChevronLeftIcon size={26} /></Link>
          <h1>{said(s.title, lang)}</h1>
          <button type="button" className={styles.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>{sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}</button>
        </header>
        <StoryArt at={scene.at} who={scene.who} by={scene.by} />
        <div ref={panel} className={styles.panel} key={id} tabIndex={-1} aria-live="polite">
          {scene.by && <p className={styles.name}>{said(NAMES[scene.by], lang)}</p>}
          <p className={scene.end ? styles.last : styles.say}>{said(scene.say, lang)}</p>
          {scene.end ? (
            <>
              <h2 className={styles.ending}><small>{t('st_ending')}</small>{said(scene.end, lang)}</h2>
              <p className={styles.found}>
                <span aria-hidden="true">{all.map((e) => <i key={e} className={found.includes(e) ? styles.got : undefined} />)}</span>
                {t('st_found', { n: String(found.length), all: String(all.length) })}{rare ? ` ${t('st_rare', { n: String(rare) })}` : ''}
              </p>
              <button type="button" className={styles.big} onClick={() => void send()}><ForwardIcon size={22} />{t('st_dare')}</button>
              <div className={styles.pair}>
                {back && <button type="button" onClick={() => setPath(back)}>{t('st_back')}</button>}
                {found.length < all.length ? <button type="button" onClick={() => setPath([s.start])}>{t('st_again')}</button> : null}
                <Link href={`/story/${next.id}`}>{t('st_next')}</Link>
              </div>
            </>
          ) : (
            <div className={styles.picks}>
              {scene.picks!.map((p) => (
                <button key={p.to + p.en} type="button" disabled={Boolean(tapped)} data-tapped={tapped === p ? p.mark ?? 'yes' : undefined} onClick={() => pick(p)}>{said(p, lang)}</button>
              ))}
            </div>
          )}
        </div>
      </article>
    </main>
  );
}
