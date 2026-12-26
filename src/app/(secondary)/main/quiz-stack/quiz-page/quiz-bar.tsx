'use client';

import { useLayoutEffect, useRef } from 'react';
import { AddIcon, FindIcon, SoundOffIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { feedSound } from '@/lib/feed/feed-sound';
import type { QuizTab } from '@/lib/stacks/feed-stack';
import { useSoundOn } from '../quiz-feed/use-feed-stage';
import styles from './quiz-bar.module.css';

const TABS: [QuizTab, string][] = [['you', 'fd_tab_you'], ['following', 'fd_tab_following'], ['games', 'fd_tab_games']];

/**
 * The Quiz tab's one bar (owner, 26 Dec 2026: the switch over a header that snapped away was wrong). It never moves and is never
 * redrawn: For you, Following and Games change under it, the line slides to the one you are on. On a phone it lies on the feed's
 * picture; over the games, and on a wide screen, it is a plain bar. `value` null: there is no feed, so only the title and search.
 */
export default function QuizBar({ value, onChange, onMake, onSearch }: { value: QuizTab | null; onChange: (tab: QuizTab) => void; onMake: () => void; onSearch: () => void }) {
  const { t, lang } = useLanguage();
  const sound = useSoundOn();
  const tabs = useRef<HTMLDivElement>(null);
  const feed = value === 'you' || value === 'following';
  // The line under the tab you are on: measured, so it fits every language and moves again when the font arrives.
  useLayoutEffect(() => {
    const el = tabs.current;
    if (!el) return;
    const place = () => {
      const on = el.querySelector<HTMLElement>('[aria-pressed="true"]');
      if (on) { el.style.setProperty('--x', `${on.offsetLeft}px`); el.style.setProperty('--w', String(on.offsetWidth)); }
    };
    place();
    const size = new ResizeObserver(place);
    size.observe(el);
    return () => size.disconnect();
  }, [value, lang]);
  return (
    <header className={`${styles.bar} ${feed ? styles.over : ''}`}>
      {value === null ? <h1 className={styles.title}>{t('page_title_quiz')}</h1> : (
        <div ref={tabs} className={styles.tabs} role="group" aria-label={t('page_title_quiz')}>
          {TABS.map(([key, words]) => (
            <button key={key} type="button" aria-pressed={value === key} onClick={() => { if (value !== key) onChange(key); }}>{t(words)}</button>
          ))}
          <i className={styles.line} aria-hidden="true" />
        </div>
      )}
      <div className={styles.acts}>
        {feed && (
          <>
            <button type="button" aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>
              {sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}
            </button>
            <button type="button" aria-label={t('fd_make')} onClick={onMake}><AddIcon size={26} /></button>
          </>
        )}
        <button type="button" aria-label={t(feed ? 'fd_search' : 'search_text')} onClick={onSearch}><FindIcon size={24} /></button>
      </div>
    </header>
  );
}
