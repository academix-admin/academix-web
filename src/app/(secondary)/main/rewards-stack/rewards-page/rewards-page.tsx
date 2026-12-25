'use client';

import TabScaffold from '@/components/TabScaffold/TabScaffold';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './rewards-page.module.css';
import cols from '@/styles/page-columns.module.css';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav } from "@academix-admin/navigation-stack";
import RewardsTitle from "./rewards-title/rewards-title";
import AcademixRatio from "./academix-ratio/academix-ratio";
import RewardsStreaks from "./rewards-streaks/rewards-streaks";
import MilestoneView from "./milestone-view/milestone-view";
import RewardsFriends from "./rewards-friends/rewards-friends";
import EarnMore from "./earn-more/earn-more";
import { PageSkeleton } from '@/components/Skeleton/Skeleton';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useComponentState, ComponentStateProps, getComponentStatus, useSettledReveal, useWaitedTooLong } from '@/hooks/use-component-state';

export default function RewardsPage() {
  const nav = useNav();
  const { theme } = useTheme();
  const { t } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_rewards'));

    const { compState, handleStateChange, getComponentState, resetComponentState, retryToken, retry } = useComponentState();

    const { loadedCount, errorCount, noneCount, loadingCount } = useMemo(
      () => getComponentStatus(compState),
      [compState]
    );

    // Page-level error ONLY on total failure (nothing loaded). If any section has data, show the
    // content — individual empty/errored sections render their own state, so we never stack a
    // page error on top of loaded content.
    // The title and Earn more always have something, so they are not counted: they hid a page where the rest failed.
    const waiting = loadedCount === 0;
    const tooLong = useWaitedTooLong(waiting, retryToken);
    const error = waiting && ((errorCount > 0 && loadingCount === 0) || tooLong);

    // Reveal the body sections together once loads settle (see useSettledReveal). The title
    // shows early; the rest stay mounted (fetching) but hidden behind one LoadingView.
    const settled = useSettledReveal(loadedCount);
    const revealed = settled && !waiting;

  return (
    <TabScaffold frameClassName={styles.mainContainer} title={<RewardsTitle />}>

      <div key={retryToken} style={{ display: revealed ? 'contents' : 'none' }}>
        {/* On a laptop: ratio, streaks and milestones on the left, friends beside them. */}
        <div className={cols.cols}>
          <div className={cols.lead}>
            <AcademixRatio onStateChange={(state) => handleStateChange('academixRatio', state)}/>
            <RewardsStreaks onStateChange={(state) => handleStateChange('rewardsStreaks', state)}/>
            <MilestoneView onStateChange={(state) => handleStateChange('milestoneView', state)}/>
            <EarnMore />
          </div>
          <div className={cols.rest}>
            <RewardsFriends onStateChange={(state) => handleStateChange('rewardsFriends', state)}/>
          </div>
        </div>
      </div>

      <div>
        {!revealed && !error && <PageSkeleton label={t('loading')} rows={4} />}
        {error && (<ErrorView text={t(tooLong ? 'taking_long' : 'error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />)}
      </div>

    </TabScaffold>
  );
}