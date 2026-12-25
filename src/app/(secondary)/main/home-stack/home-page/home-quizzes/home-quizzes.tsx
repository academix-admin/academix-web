'use client';

import { useEffect, useRef } from 'react';
import { useIsTop, useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useFeedSearch, useFeedTopics } from '@/lib/stacks/feed-stack';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ShieldIcon } from '@/components/Icons/Icons';
import styles from './home-quizzes.module.css';

/** Free quizzes rising near you, as posters to tap (Part XI). Nothing shows until there is a feed, or when you have played them all. */
export default function HomeQuizzes() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { userData } = useUserData();
  const { topics } = useFeedTopics(userData?.usersId, lang);
  const { found, reload } = useFeedSearch(lang, '', topics.state === 'ready');
  // Back from a quiz: it is played now, so it leaves the row.
  const isTop = useIsTop();
  const covered = useRef(false);
  useEffect(() => {
    if (!isTop) covered.current = true;
    else if (covered.current) { covered.current = false; reload(); }
  }, [isTop, reload]);

  const fresh = (found.data?.quizzes ?? []).filter((q) => !q.played && !q.maker.me).slice(0, 10);
  if (topics.state !== 'ready' || !fresh.length) return null;
  return (
    <section className={styles.section} aria-labelledby="home-quizzes">
      <div className={styles.head}>
        <h2 id="home-quizzes">{t(found.data?.state ? 'fd_rising_near' : 'fd_rising')}</h2>
        <button type="button" onClick={() => nav.push('feed_search')}>{t('hm_see_all')}</button>
      </div>
      <div className={styles.strip}>
        {fresh.map((q) => (
          <button key={q.id} type="button" className={styles.poster} onClick={() => nav.push('feed_play', { quizId: q.id })}>
            <FeedScene scene={q.scene} still />
            {q.checked && <i><ShieldIcon size={20} label={t('fd_checked')} /></i>}
            <b>{q.title}</b>
            <span>{q.maker.official ? 'Academix' : q.maker.username}</span>
          </button>
        ))}
      </div>
    </section>
  );
}
