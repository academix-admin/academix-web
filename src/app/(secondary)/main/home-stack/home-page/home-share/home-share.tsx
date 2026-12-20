'use client';

import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import actions from '@/styles/actions.module.css';
import styles from './home-share.module.css';

/**
 * The way into the share loop from Home (ACADEMIX_PLAN Part VIII §10): make a quiz about yourself,
 * share the link, and friends play without signing up.
 */
export default function HomeShare() {
  const { t } = useLanguage();
  const nav = useNav();
  return (
    <section className={styles.card} aria-labelledby="home-share-title">
      <div>
        <h2 id="home-share-title" className={styles.title}>{t('share_home_title')}</h2>
        <p className={styles.body}>{t('share_home_body')}</p>
      </div>
      <button type="button" className={`${actions.primary} ${styles.button}`} onClick={() => nav.push('share_maker')}>
        {t('share_home_action')}
      </button>
    </section>
  );
}
