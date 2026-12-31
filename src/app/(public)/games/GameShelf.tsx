'use client';

import { useRouter } from 'next/navigation';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import GameTiles from './GameTiles';
import styles from './games.module.css';

/** All the quick games, open to everybody. */
export default function GameShelf() {
  const { t } = useLanguage(), { theme } = useTheme(), router = useRouter();
  return (
    <main className={styles.shelf}>
      <PinnedHeader title={t('gm_title')} theme={theme as 'light' | 'dark'} showBack onBack={() => (window.history.length > 1 ? router.back() : router.replace('/'))} />
      <p className={styles.lead}>{t('gm_line')}</p>
      <GameTiles />
    </main>
  );
}
