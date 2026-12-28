'use client';

import Image from 'next/image';
import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import styles from './LandingHero.module.css';
import { PlayIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';

/**
 * The landing's first screen (ACADEMIX_PLAN Part VIII 5.4, pair E1). The same picture, title and
 * line as the app's first intro slide. Playing comes first and needs no account (26 Dec); an account is one tap further. Phone:
 * picture, then the words and buttons. Wide page: words at the left, picture at the right.
 */
export default function LandingHero({ games }: { games: boolean }) {
  const { t } = useLanguage();

  return (
    <section className={styles.hero}>
      <div className={styles.art}>
        <Image
          src="/assets/svg/academix-landing-hero-2.svg"
          alt=""
          width={1280}
          height={740}
          className={styles.picture}
          priority
        />
      </div>
      <div className={styles.copy}>
        <h1 className={styles.title}>{t('com.len.win')}</h1>
        <p className={styles.lead}>{t(games ? 'intro_play_body' : 'lh_free')}</p>
        <div className={styles.actions}>
          <Link className={actions.primary} href="/play">
            <PlayIcon size={24} />{t('lh_play')}
          </Link>
          <Link className={actions.secondary} href="/signup">
            {t('sign_up')}
          </Link>
          <Link className={actions.link} href="/login">
            {t('pf_have')}
          </Link>
        </div>
      </div>
    </section>
  );
}
