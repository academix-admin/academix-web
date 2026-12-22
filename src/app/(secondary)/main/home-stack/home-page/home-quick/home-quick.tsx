'use client';

import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import styles from './home-quick.module.css';

/**
 * Home's three buttons (5.4g; owner, 22 Dec: "the buttons should be play, make and invite"): play a
 * quiz, make a challenge for friends, invite friends. The balance sits small in the header.
 */
export default function HomeQuick() {
  const { t } = useLanguage();
  const nav = useNav();
  return (
    <section className={styles.quick} aria-label={t('hq_label')}>
      <button type="button" className={styles.tile} onClick={() => void nav.goToGroupId('quiz-stack')}>
        <span className={styles.icon} aria-hidden="true">
          <svg width="22" height="22" viewBox="0 0 24 24"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor" /></svg>
        </span>
        <span className={styles.tileLabel}>{t('hq_play')}</span>
      </button>
      <button type="button" className={styles.tile} onClick={() => nav.push('share_maker')}>
        <span className={styles.icon} aria-hidden="true">
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M12 5v14M5 12h14" /></svg>
        </span>
        <span className={styles.tileLabel}>{t('hq_make')}</span>
      </button>
      <button type="button" className={styles.tile} onClick={() => void nav.goToGroupId('rewards-stack', { section: 'friends' })}>
        <span className={styles.icon} aria-hidden="true">
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><circle cx="9" cy="8" r="3.5" /><path d="M3 19c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5M17 8v6M14 11h6" /></svg>
        </span>
        <span className={styles.tileLabel}>{t('hq_invite')}</span>
      </button>
    </section>
  );
}
