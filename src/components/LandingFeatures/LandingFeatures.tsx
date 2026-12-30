'use client';

import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import PlacePicture from '@/components/PlacePicture/PlacePicture';
import type { Place } from '@/lib/place-pictures';
import styles from './LandingFeatures.module.css';

/** What a visitor can do here, each on its own picture and one tap away. Everything on this list works today. */
const CARDS: [key: string, place: Place, href: string][] = [
  ['answer', 'front_answer', '/play'], ['story', 'front_story', '/story'], ['make', 'front_make', '/try/quiz'], ['practise', 'front_practise', '/practise'], ['prize', 'front_prize', '/payout'],
  ['group', 'front_group', '/try/group'], ['earn', 'front_earn', '/instructions#roles'], ['rewards', 'front_rewards', '/rewards'], ['fair', 'front_fair', '/rules'],
];

/** `games`: while games with an entry are shut, nothing here speaks of prizes. */
export default function LandingFeatures({ games }: { games: boolean }) {
  const { t } = useLanguage(), words = (key: string) => (key === 'earn' && !games ? 'lf_earn_free' : `lf_${key}`);
  return (
    <section className={styles.features} aria-labelledby="front-do">
      <h2 id="front-do">{t('lf_title')}</h2>
      <ul>
        {CARDS.filter(([key]) => games || (key !== 'prize' && key !== 'rewards')).map(([key, place, href]) => (
          <li key={key}>
            <Link href={href}>
              <PlacePicture place={place} />
              <b>{t(words(key))}</b><span>{t(`${words(key)}_line`)}</span>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
