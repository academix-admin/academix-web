'use client';

import { useEffect, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './page.module.css';
import actions from '@/styles/actions.module.css';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { ChevronLeftIcon } from '@/components/Icons/Icons';

/**
 * Welcome (ACADEMIX_PLAN Part VIII 5.4, pair E2; the app's WelcomeScreen has the same layout).
 * One title, a short line, the two ways in (sign up first) and the legal line as links. On a wide
 * page the animation moves to a brand panel beside the form.
 */
export default function Welcome() {
  const { applyTheme } = useTheme();
  const { t } = useLanguage();
  const router = useRouter();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  return (
    <main className={applyTheme(styles, 'container')}>
      <div className={styles.layout}>
        <div className={styles.top}>
          {canGoBack ? (
            <button type="button" className={styles.back} onClick={() => router.back()} aria-label={t('back')}>
              <ChevronLeftIcon size={24} />
            </button>
          ) : (
            <span />
          )}
          <Link href="/" className={styles.logo} aria-label="Academix">
            <Image src="/assets/image/academix-logo.png" alt="" width={36} height={36} priority />
          </Link>
        </div>

        <div className={styles.art}>
          <CachedLottie
            id="welcome"
            src="/assets/lottie/welcome_lottie_1.json"
            className={styles.lottie}
            restoreProgress
          />
          <p className={styles.brandLine}>{t('com.len.win')}</p>
        </div>

        <div className={styles.panel}>
          <h1 className={styles.title}>{t('let_get_started')}</h1>
          <p className={styles.lead}>{t('welcome_subtitle')}</p>

          <div className={styles.actions}>
            <Link className={actions.primary} href="/signup">
              {t('sign_up')}
            </Link>
            <Link className={actions.secondary} href="/login">
              {t('login')}
            </Link>
          </div>

          <p className={styles.legal}>
            {t('by_creating_account')} <Link href="/privacy">{t('privacy_policy')}</Link> {t('and')}{' '}
            <Link href="/terms">{t('terms_of_service')}</Link>.
          </p>
        </div>
      </div>
    </main>
  );
}
