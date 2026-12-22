'use client';

import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useNav, Scaffold } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import Rewards from '@/app/(public)/rewards/page';
import styles from './rewards-info.module.css';
import { resolvedParams } from '@/utils/resolved-params';

/**
 * How rewards work, inside the signed-in app (Reward tab: the Academix Ratio row and the streak info).
 * The page is the public /rewards one; the header sits in the Scaffold's app bar so it never covers
 * the page (a fixed Header over a plain <main> did, as on the transaction page before 21 Dec).
 */
export default function RewardsInfo({ sectionId }: { sectionId?: string | null }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_rewards_info'));
  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<Header title={t('reward_text')} theme={theme} onBack={() => nav.pop()} position="static" />}
    >
      <Rewards searchParams={resolvedParams({ req: 'reward', to: sectionId ?? null })} />
    </Scaffold>
  );
}
