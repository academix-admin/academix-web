'use client';

import { useState } from 'react';
import FeedScene from '@/components/FeedScene/FeedScene';
import { StarIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { isReady, waiting, type Goals } from '@/lib/goals/goal-rules';
import Burst from '../../quiz-stack/quiz-feed/burst';
import styles from './goals.module.css';

/** The stars a person holds, and one tap for everything that is ready. */
export default function LeadCard({ held, line, scene, onCollect }: { held: Goals; line: string; scene: string; onCollect: () => Promise<boolean> }) {
  const { t, lang } = useLanguage(), ready = held.goals.filter(isReady), sum = ready.reduce((a, g) => a + waiting(g), 0), [burst, setBurst] = useState(0);
  return (
    <section className={styles.lead}>
      <div className={styles.picture} aria-hidden="true"><FeedScene scene={scene} live still /></div>
      {burst > 0 && <Burst key={burst} hot="#ffd84d" />}
      <p className={styles.sum}><StarIcon /><b key={held.stars}>{held.stars.toLocaleString(lang)}</b><span>{t('gl_stars')}</span></p>
      <p className={styles.line} role="status">{line}</p>
      {sum > 0 && <button type="button" onClick={() => { setBurst((x) => x + 1); void onCollect(); }}>{t('gl_take_all', { n: sum.toLocaleString(lang) })}</button>}
    </section>
  );
}
