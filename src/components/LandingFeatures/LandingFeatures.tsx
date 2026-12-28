'use client';

import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import { placePicture, type Place } from '@/lib/place-pictures';
import styles from './LandingFeatures.module.css';

/** What a visitor can do here, each on its own picture and one tap away. Everything on this list works today. */
const CARDS: [key: string, place: Place, href: string][] = [
  ['answer', 'front_answer', '/play'], ['make', 'front_make', '/try/quiz'], ['practise', 'front_practise', '/practise'], ['prize', 'front_prize', '/payout'],
  ['group', 'front_group', '/try/group'], ['earn', 'front_earn', '/instructions#roles'], ['rewards', 'front_rewards', '/rewards'], ['fair', 'front_fair', '/rules'],
];

export default function LandingFeatures() {
  const { t } = useLanguage();
  return (
    <section className={styles.features} aria-labelledby="front-do">
      <h2 id="front-do">{t('lf_title')}</h2>
      <ul>
        {CARDS.map(([key, place, href]) => (
          <li key={key}>
            <Link href={href}>
              {/* eslint-disable-next-line @next/next/no-img-element -- our own drawing, 3 KB, nothing to resize */}
              <img src={placePicture(place)} alt="" width={400} height={400} loading="lazy" decoding="async" />
              <b>{t(`lf_${key}`)}</b><span>{t(`lf_${key}_line`)}</span>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
