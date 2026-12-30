'use client';

import { memo } from 'react';
import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import { endingsOf, said, type Story } from '@/lib/story/story-rules';
import StoryArt from './StoryArt';
import styles from './story.module.css';

/** A story met in the feed, between two quizzes: its first scene, its line, and one button. */
function StoryCard({ story: s }: { story: Story }) {
  const { t, lang } = useLanguage();
  return (
    <article className={styles.met} aria-label={said(s.title, lang)}>
      <StoryArt at={s.cover} who={s.people} />
      <div className={styles.panel}>
        <p className={styles.name}>{t('st_title')}</p>
        <h2 className={styles.say}>{said(s.line, lang)}</h2>
        <p className={styles.found}>{t('st_endings', { all: String(endingsOf(s).length) })}</p>
        <Link className={styles.big} href={`/story/${s.id}`}>{t('st_play')}</Link>
      </div>
    </article>
  );
}
export default memo(StoryCard);
