'use client';

import TabScaffold from '@/components/TabScaffold/TabScaffold';
import SetPinPrompt from '@/components/SetPinPrompt/SetPinPrompt';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './home-page.module.css';
import cols from '@/styles/page-columns.module.css';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav } from "@academix-admin/navigation-stack";
import HomeTitle from "./home-title/home-title";
import HomeExperience from "./home-experience/home-experience";
import HomePerformance from "./home-performance/home-performance";
import HomeStatistics from "./home-statistics/home-statistics";
import HomeQuizHistory from "./home-quiz-history/home-quiz-history";
import HomeQuick from "./home-quick/home-quick";
import HomeTonight from "./home-tonight/home-tonight";
import HomeQuizzes from "./home-quizzes/home-quizzes";
import HomeSkeleton from './home-skeleton';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useComponentState, ComponentStateProps, getComponentStatus, useSettledReveal, useWaitedTooLong } from '@/hooks/use-component-state';
import SponsoredCard from '@/components/SponsoredCard/SponsoredCard';



export default function HomePage() {
  const nav = useNav();
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_home'));
  const { compState, handleStateChange, getComponentState, resetComponentState, retryToken, retry } = useComponentState();

  const { loadedCount, errorCount, noneCount, loadingCount } = useMemo(
    () => getComponentStatus(compState),
    [compState]
  );

  // we have an error but not all loaded yet
  // Page-level error ONLY on total failure (nothing loaded) — never stack an error over loaded content.
  // The title is not counted: it always has something to show, which hid a page where all the rest failed.
  const waiting = loadedCount === 0;
  const tooLong = useWaitedTooLong(waiting, retryToken);
  const error = waiting && ((errorCount > 0 && loadingCount === 0) || tooLong);

  // Reveal the body sections TOGETHER once their loads settle, instead of painting them in
  // one-by-one. On a cold start (e.g. right after Google sign-in — a full-page reload) each
  // section fetches its own data at a different time, which looked like an empty body filling
  // piece by piece. The sections stay MOUNTED while hidden (display:none still runs their
  // effects/fetches), so nothing is delayed; we just hold the reveal until things settle.
  const settled = useSettledReveal(loadedCount);
  // Nothing yet: the page's shape stays (it gave way to a blank body after 4 seconds). Once it has failed,
  // Play, Make and Invite still show above the message.
  const revealed = (settled && !waiting) || error;

  return (
    <TabScaffold frameClassName={applyTheme(styles, 'mainContainer')} title={<HomeTitle />}>
      {/* An account with no PIN is asked to set one (E6). */}
      <SetPinPrompt />


      {/* Body: mounted (so it fetches) but hidden until the sections settle, then revealed
          all at once — no piecemeal fill. */}
      <div key={retryToken} style={{ display: revealed ? 'contents' : 'none' }}>
        {/* On a laptop: your progress on the left, the history beside it. */}
        <div className={cols.cols}>
          <div className={cols.lead}>
            {/* Owner, 22 Dec: your level stays top-most; then Play, Make, Invite. The Make a challenge
                panel is now the Make button (the panel is HomeShare, unused here). */}
            <HomeExperience onStateChange={(state) => handleStateChange('homeExperience', state)} />
            <HomeTonight />
            <HomeQuick />
            <HomeQuizzes />
            <SponsoredCard placement="home_banner" />
            <HomePerformance onStateChange={(state) => handleStateChange('homePerformance', state)} />
            <HomeStatistics onStateChange={(state) => handleStateChange('homeStatistics', state)} />
          </div>
          {/* When the whole page failed it says so once, below: not here as well. */}
          <div className={cols.rest} style={error ? { display: 'none' } : undefined}>
            <HomeQuizHistory onStateChange={(state) => handleStateChange('homeQuizHistory', state)} />
          </div>
        </div>
      </div>

      <div>
        {!revealed && <HomeSkeleton label={t('loading')} />}
        {error && (
          <ErrorView text={t(tooLong ? 'taking_long' : 'error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />
        )}
      </div>
    </TabScaffold>
  );
}
