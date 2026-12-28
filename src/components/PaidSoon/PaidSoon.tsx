'use client';

import FeedScene from '@/components/FeedScene/FeedScene';
import { useLanguage } from '@/context/LanguageContext';
import { useOpen } from '@/lib/stacks/open-stack';
import styles from './PaidSoon.module.css';

/** In the place of what is shut: paid games open soon, and one tap to be told. Nothing while they are open. */
export default function PaidSoon() {
  const { t } = useLanguage();
  const { games, tell, told, tellMe, saving } = useOpen();
  if (games) return null;
  return (
    <section className={styles.card} aria-labelledby="paid-soon">
      <div className={styles.picture} aria-hidden="true"><FeedScene scene="trophy" still /></div>
      <h2 id="paid-soon">{t('ps_title')}</h2>
      <p role="status">{t(told ? 'ps_told' : 'ps_line')}</p>
      {tell && <button type="button" aria-pressed={told} disabled={saving} onClick={() => void tellMe(!told)}>{t(told ? 'ps_stop' : 'ps_tell')}</button>}
    </section>
  );
}
