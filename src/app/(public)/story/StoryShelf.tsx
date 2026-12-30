'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { STORIES, endingsOf, said, storyDevice } from '@/lib/story/story-rules';
import StoryArt from './StoryArt';
import styles from './story.module.css';

/** Every story, each on its own picture, with how many of its endings this device has found. */
export default function StoryShelf() {
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { theme } = useTheme();
  const [found, setFound] = useState<Record<string, string[]>>({});
  useEffect(() => { setFound(storyDevice.read()); }, []);
  return (
    <main className={styles.shelf}>
      <PinnedHeader title={t('st_title')} theme={theme as 'light' | 'dark'} showBack onBack={() => (window.history.length > 1 ? router.back() : router.replace('/'))} />
      <p className={styles.lead}>{t('st_line')}</p>
      <ul>
        {STORIES.map((s) => {
          const all = endingsOf(s), n = found[s.id]?.length ?? 0;
          return (
            <li key={s.id}>
              <Link href={`/story/${s.id}`}>
                <StoryArt at={s.cover} who={s.people} />
                <span className={styles.words}><b>{said(s.title, lang)}</b><span>{said(s.line, lang)}</span><em>{t(n ? 'st_found' : 'st_endings', { n: String(n), all: String(all.length) })}</em></span>
              </Link>
            </li>
          );
        })}
      </ul>
    </main>
  );
}
