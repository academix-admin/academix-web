'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from '../home-sections.module.css';
import { CheckCircleIcon, TrophyIcon } from '@/components/Icons/Icons';

const TimeIcon = () => (
  <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm0 18a8 8 0 1 1 0-16 8 8 0 0 1 0 16zm.5-13H11v6l5.2 3.2.8-1.3-4.5-2.7V7z"/></svg>
);
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserEngagementModel } from '@/models/user-engagement';
import { ComponentStateProps } from '@/hooks/use-component-state';

export default function HomeStatistics({ onStateChange }: ComponentStateProps) {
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
      if(!userEngagement){
          onStateChange?.('none');
      }else{
          onStateChange?.('data');
      }
    }, [userEngagement]);

  if (!userEngagement) return null;

  const questions = userEngagement.userEngagementProgressQuestions;
  const quiz = userEngagement.userEngagementProgressWinCount;
  const time = userEngagement.userEngagementProgressTime;

  const tQuestions = userEngagement.userEngagementTotalQuestions;
  const tQuiz = userEngagement.userEngagementProgressQuizCount;
  const tTime = userEngagement.userEngagementTotalTime;

  const formatTime = (time: number) => {
    const milliseconds = Math.floor(time) * 1000;

    if (milliseconds < 1000) {
      return `${milliseconds}ms`;
    }

    const seconds = Math.floor(milliseconds / 1000);
    if (seconds < 60) {
      return `${seconds}s`;
    }

    const minutes = Math.floor(seconds / 60);
    const remainingSeconds = seconds % 60;
    if (minutes < 60) {
      return `${minutes}m ${remainingSeconds}s`;
    }

    const hours = Math.floor(minutes / 60);
    const remainingMinutes = minutes % 60;
    return `${hours}h ${remainingMinutes}m`;
  };

  const n = (v: number) => Math.round(v).toLocaleString(lang);
  const share = (part: number, whole: number) => (whole > 0 ? `${Math.round((part / whole) * 100)}%` : '');

  // All time, every figure with what it counts (5.4b: three green cards of two unlabelled numbers each).
  const rows: { icon: React.ReactNode; label: string; value: React.ReactNode; share?: string }[] = [
    { icon: <TrophyIcon />, label: t('home_all_won'), value: <>{n(quiz)} <small>{t('home_of', { total: n(tQuiz) })}</small></>, share: share(quiz, tQuiz) },
    { icon: <CheckCircleIcon />, label: t('home_all_answered'), value: <>{n(questions)} <small>{t('home_of', { total: n(tQuestions) })}</small></>, share: share(questions, tQuestions) },
    { icon: <TimeIcon />, label: t('home_all_time'), value: <>{formatTime(time)} <small>{t('home_of_allowed', { total: formatTime(tTime) })}</small></> },
  ];

  return (
    <section className={styles.section} aria-labelledby="home-all">
      <h2 id="home-all" className={styles.title}>{t('home_all_title')}</h2>
      <div className={`${styles.card} ${styles.rows}`} style={{ padding: '4px 0' }}>
        {rows.map((r) => (
          <div key={r.label} className={styles.row}>
            <span className={styles.rowIcon} aria-hidden="true">{r.icon}</span>
            <span className={styles.rowText}>
              <span className={styles.rowLabel}>{r.label}</span>
              <span className={styles.rowValue}>{r.value}</span>
            </span>
            {r.share && <span className={styles.rowShare}>{r.share}</span>}
          </div>
        ))}
      </div>
    </section>
  );
}
