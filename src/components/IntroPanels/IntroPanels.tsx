'use client';

import { useLanguage } from '@/context/LanguageContext';
import {
  CheckCircleIcon,
  CheckIcon,
  ChevronUpIcon,
  EditNoteIcon,
  LockIcon,
  SchoolIcon,
  VerifiedIcon,
} from '@/components/Icons/Icons';
import styles from './IntroPanels.module.css';

/**
 * The role ladder: Student (where everyone starts, checked), then Creator and Reviewer, locked until
 * earned. An illustration, not data. Shown on the landing (IntroPanels) and at sign-up step 5; the
 * app's IntroRolesPanel draws the same ladder.
 */
export function RoleLadderPanel({ className }: { className?: string }) {
  const { t } = useLanguage();
  return (
    <div className={`${styles.panel}${className ? ` ${className}` : ''}`} aria-hidden="true">
      <div className={styles.rung}>
        <span className={styles.rungIcon}><VerifiedIcon size={22} /></span>
        <span className={styles.rungText}><span className={styles.rungName}>{t('intro_role_reviewer')}</span></span>
        <span className={styles.rungEnd}><LockIcon size={20} /></span>
      </div>
      <span className={styles.step}><ChevronUpIcon size={22} /></span>
      <div className={styles.rung}>
        <span className={styles.rungIcon}><EditNoteIcon size={22} /></span>
        <span className={styles.rungText}><span className={styles.rungName}>{t('intro_role_creator')}</span></span>
        <span className={styles.rungEnd}><LockIcon size={20} /></span>
      </div>
      <span className={styles.step}><ChevronUpIcon size={22} /></span>
      <div className={`${styles.rung} ${styles.current}`}>
        <span className={styles.rungIcon}><SchoolIcon size={22} /></span>
        <span className={styles.rungText}>
          <span className={styles.rungName}>{t('intro_role_student')}</span>
          <span className={styles.rungNote}>{t('roles_signup_base')}</span>
        </span>
        <span className={styles.rungEnd}><CheckCircleIcon size={20} /></span>
      </div>
    </div>
  );
}

/**
 * The app's intro slides 2 and 3, drawn the same way (ACADEMIX_PLAN 5.4, pair E1; the app's
 * `app_introduction/view/intro_visuals.dart`): roles are earned, keep your streak. Illustrations,
 * not data: the real ladder is "Grow into a role" below, from fetch_role_ladder_public.
 */
export default function IntroPanels() {
  const { t } = useLanguage();
  const letters = t('intro_week_letters').split(',');
  const played = 5;

  return (
    <section className={styles.band}>
      <article className={styles.item}>
        <RoleLadderPanel />
        <h2 className={styles.title}>{t('intro_roles_title')}</h2>
        <p className={styles.body}>{t('intro_roles_body')}</p>
      </article>

      <article className={styles.item}>
        <div className={styles.panel} aria-hidden="true">
          <div className={styles.streakHead}>
            <span className={styles.streakCount}>{played}</span>
            <span className={styles.streakLabel}>{t('intro_day_streak')}</span>
          </div>
          <div className={styles.week}>
            {letters.map((l, i) => (
              <span key={i} className={styles.day}>
                <span className={`${styles.dot} ${i < played ? styles.played : ''}`}>
                  {i < played && <CheckIcon size={20} />}
                </span>
                <span className={styles.letter}>{l}</span>
              </span>
            ))}
          </div>
          <div className={styles.stats}>
            <span className={styles.stat}>
              <span className={styles.statValue}>12</span>
              <span className={styles.statLabel}>{t('intro_quizzes')}</span>
            </span>
            <span className={styles.stat}>
              <span className={styles.statValue}>82%</span>
              <span className={styles.statLabel}>{t('intro_accuracy')}</span>
            </span>
          </div>
        </div>
        <h2 className={styles.title}>{t('intro_streak_title')}</h2>
        <p className={styles.body}>{t('intro_streak_body')}</p>
      </article>
    </section>
  );
}
