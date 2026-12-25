'use client';

import TabScaffold from '@/components/TabScaffold/TabScaffold';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './profile-page.module.css';
import cols from '@/styles/page-columns.module.css';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav } from "@academix-admin/navigation-stack";
import { useComponentState, ComponentStateProps, getComponentStatus, useSettledReveal } from '@/hooks/use-component-state';
import ProfileTitle from './profile-title/profile-title'
import ProfileOverview from './profile-overview/profile-overview'
import ProfileAccounts from './profile-accounts/profile-accounts'
import ProfileContacts from './profile-contacts/profile-contacts'
import ProfileLegal from './profile-legal/profile-legal'
import ProfileLinks from './profile-links/profile-links'
import { PageSkeleton } from '@/components/Skeleton/Skeleton';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';


export default function ProfilePage() {
  const nav = useNav();
  const { theme } = useTheme();
  const { t } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_profile'));

      const { compState, handleStateChange, getComponentState, resetComponentState, retryToken, retry } = useComponentState();

      const { loadedCount, errorCount, noneCount, loadingCount } = useMemo(
        () => getComponentStatus(compState),
        [compState]
      );


    // we have an error but not all loaded yet
    // Page-level error ONLY on total failure (nothing loaded) — never stack an error over loaded content.
    const error = loadedCount === 0 && errorCount > 0;

    // Reveal the body sections together once loads settle. Sections stay mounted (fetching)
    // while hidden — the previous `{show && ...}` gating UNMOUNTED them, so they never
    // fetched while hidden.
    const revealed = useSettledReveal(loadedCount);

  return (
    <TabScaffold frameClassName={styles.mainContainer} title={<ProfileTitle onStateChange={(state) => handleStateChange('profileTitle', state)}/>}>


      <div key={retryToken} style={{ display: revealed ? 'contents' : 'none' }}>
        {/* On a laptop: who you are and your account on the left, the links beside them. */}
        <div className={cols.cols}>
          <div className={cols.lead}>
            <ProfileOverview onStateChange={(state) => handleStateChange('profileOverview', state)}/>
            <ProfileAccounts onStateChange={(state) => handleStateChange('profileAccounts', state)}/>
          </div>
          <div className={cols.rest}>
            <ProfileLinks onStateChange={(state) => handleStateChange('profileLinks', state)}/>
            <ProfileContacts onStateChange={(state) => handleStateChange('profileContacts', state)}/>
            <ProfileLegal onStateChange={(state) => handleStateChange('profileLegal', state)}/>
          </div>
        </div>
      </div>

                 <div>
                 {revealed && error && (<ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />)}
                       {!revealed && <PageSkeleton label={t('loading')} rows={4} />}
                 </div>

    </TabScaffold>
  );
}