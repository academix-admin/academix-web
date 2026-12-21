'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from '../home-sections.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserEngagementModel } from '@/models/user-engagement';
import { ComponentStateProps } from '@/hooks/use-component-state';

export default function HomeExperience({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const { userData, userData$ } = useUserData();

  const [userEngagement, demandUserEngagement, setUserEngagement] = useDemandState<UserEngagementModel | null>(
    null,
    {
      key: "engagementData",
      persist: true,
      scope: "secondary_flow",
      deps: [lang],
    }
  );

  useEffect(() => {
    if(!userData)return;
    demandUserEngagement(async ({ get, set }) => {
      onStateChange?.('loading');
      try {
        const { data, error } = await supabaseBrowser.rpc("get_user_engagement", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;

        const engagement = new UserEngagementModel(data.user_engagement_details);
        if (data.status === "EngagementStatus.success") {
          set(engagement);
                onStateChange?.('data');

        }
      } catch (err) {
        console.error("[HomeExperience] demand error:", err);
      }
    });
  }, [lang, userData, demandUserEngagement]);

    useEffect(() => {
        if(userEngagement){
            onStateChange?.('data');
        }else{
           onStateChange?.('none');
        }
    }, [userEngagement]);

  if (!userEngagement) return null;

  const progress = userEngagement.userEngagementProgressPointsDetails;
  const pct = Math.max(0, Math.min(100, progress.currentProgressPercent || 0));
  const toNext = Math.max(0, Math.round(progress.pointsToNextLevel || 0)).toLocaleString(lang);

  // Your level in words: the level, how far to the next one, and a bar between the two
  // (ACADEMIX_PLAN 5.4b, 21 Dec: it was "53933 points to next level" over a bar marked "P").
  return (
    <section className={styles.section} aria-labelledby="home-level">
      <h2 id="home-level" className={styles.title}>{t('home_level_title')}</h2>
      <div className={styles.card}>
        <div className={styles.levelTop}>
          <span className={styles.levelBadge} aria-hidden="true">{progress.engagementLevelsId}</span>
          <span>
            <span className={styles.levelName}>{progress.engagementLevelsIdentity}</span>
            <br />
            <span className={styles.levelNext}>{t('home_level_to_next', { value: toNext, level: String(progress.nextEngagementLevelsId) })}</span>
          </span>
        </div>
        <div className={styles.bar} role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(pct)} aria-label={t('home_level_title')}>
          <span className={styles.barFill} style={{ width: `${pct}%` }} />
        </div>
        <div className={styles.barEnds}>
          <span>{t('home_level_n', { level: String(progress.engagementLevelsId) })}</span>
          <span>{t('home_level_n', { level: String(progress.nextEngagementLevelsId) })}</span>
        </div>
      </div>
    </section>
  );
}
