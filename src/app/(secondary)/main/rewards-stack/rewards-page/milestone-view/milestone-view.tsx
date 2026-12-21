'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './milestone-view.module.css';
import { ChevronRightIcon, FlagIcon, TrophyIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { MissionData } from '@/models/mission-model';
import { AchievementsData } from '@/models/achievements-model';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";
import { useMissionData } from '@/lib/stacks/milestone-stack';
import { useAchievementsData } from '@/lib/stacks/milestone-stack';

export default function MilestoneView({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const { userData, userData$ } = useUserData();
  const nav = useNav();
  const isTop = nav.isTop();

  const [missionData, demandMissionData, setMissionData] = useMissionData(lang);

  const [achievementsData, demandAchievementsData, setAchievementsData] = useAchievementsData(lang);

  useEffect(() => {
      if(!userData)return;
    demandMissionData(async ({ get, set }) => {
      try {
        onStateChange?.('loading');
        const { data, error } = await supabaseBrowser.rpc("get_user_missions_count", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;

        const missionData = new MissionData(data.mission_data);

        if (data.status === "MissionStatus.success") {
          set(missionData);
          return;
        }
      } catch (err) {
        console.error("[Mission] demand error:", err);
        onStateChange?.('error');
      }
    });
  }, [lang, userData, demandMissionData]);

  useEffect(() => {
    if(!userData)return;
    demandAchievementsData(async ({ get, set }) => {
      try {
        onStateChange?.('loading');
        const { data, error } = await supabaseBrowser.rpc("get_user_achievements_count", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;

        const achievementData = new AchievementsData(data.achievements_data);

        if (data.status === "AchievementStatus.success") {
          set(achievementData);
          return;
        }
      } catch (err) {
        console.error("[Achievements] demand error:", err);
        onStateChange?.('error');
      }
    });
  }, [lang, userData, demandAchievementsData]);

  useEffect(() => {
      if(missionData && achievementsData){
          onStateChange?.('data');
      }else{
         onStateChange?.('none');
      }
  }, [missionData, achievementsData]);

  const handleMissionClick = () => {
    // Navigate to mission screen
    nav.push('mission_page');
  };

  const handleAchievementClick = () => {
    // Navigate to achievements screen
        nav.push('achievements_page');

  };

  if (!missionData || !achievementsData) return null;

  // Milestones in words (ACADEMIX_PLAN 5.4b, 21 Dec): each a row with what it is, how many are done
  // and how many rewards wait to be claimed. They were two green blocks reading "1/1 MISSIONS".
  const rows = [
    { key: 'missions', icon: <FlagIcon />, label: t('missions_text'), done: missionData.missionCompleted, total: missionData.missionCount, toClaim: missionData.missionNotRewarded, onClick: handleMissionClick },
    { key: 'achievements', icon: <TrophyIcon />, label: t('achievements_text'), done: achievementsData.achievementsCompleted, total: achievementsData.achievementsCount, toClaim: achievementsData.achievementsNotRewarded, onClick: handleAchievementClick },
  ];

  return (
    <section className={styles.section} aria-labelledby="milestones-title">
      <h2 id="milestones-title" className={styles.title}>{t('milestone_text')}</h2>
      <ul className={styles.list}>
        {rows.map((r) => (
          <li key={r.key}>
            <button type="button" className={styles.row} onClick={r.onClick}>
              <span className={styles.icon} aria-hidden="true">{r.icon}</span>
              <span className={styles.text}>
                <span className={styles.label}>{r.label}</span>
                <span className={styles.detail}>{t('ms_done', { done: String(r.done), total: String(r.total) })}</span>
              </span>
              {r.toClaim > 0 && <span className={styles.claim}>{t('ms_to_claim', { count: String(r.toClaim) })}</span>}
              <ChevronRightIcon size={18} aria-hidden="true" className={styles.chevron} />
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}