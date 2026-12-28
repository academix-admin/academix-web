'use client';

import Rewards from '@/app/(public)/rewards/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

/** How rewards work, from the Reward tab: the Academix Ratio row and the streak open it at their own part. */
export default function RewardsInfo({ sectionId }: { sectionId?: string | null }) {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_rewards_info')} title={t('reward_text')}><Rewards searchParams={resolvedParams({ req: 'reward', to: sectionId ?? null })} /></GuideFrame>;
}
