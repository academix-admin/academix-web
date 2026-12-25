'use client';

import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { AddIcon, PersonAddIcon, PlayIcon } from '@/components/Icons/Icons';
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
        <PlayIcon size={34} />
        <span className={styles.tileLabel}>{t('hq_play')}</span>
      </button>
      <button type="button" className={styles.tile} onClick={() => nav.push('share_maker')}>
        <AddIcon size={34} />
        <span className={styles.tileLabel}>{t('hq_make')}</span>
      </button>
      <button type="button" className={styles.tile} onClick={() => void nav.goToGroupId('rewards-stack', { section: 'friends' })}>
        <PersonAddIcon size={34} />
        <span className={styles.tileLabel}>{t('hq_invite')}</span>
      </button>
    </section>
  );
}
