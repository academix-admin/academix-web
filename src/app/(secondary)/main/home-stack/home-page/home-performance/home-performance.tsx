'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from '../home-sections.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { DailyPerformanceModel } from '@/models/daily-performance';
import { ComponentStateProps } from '@/hooks/use-component-state';

export default function HomePerformance({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const { userData, userData$ } = useUserData();

  const [performanceData, demandPerformanceData, setPerformanceData] = useDemandState<DailyPerformanceModel | null>(
    null,
    {
      key: "performanceData",
      persist: true,
      scope: "secondary_flow",
      deps: [lang],
    }
  );

  useEffect(() => {
      if(!userData)return;
    demandPerformanceData(async ({ get, set }) => {
      try {
        onStateChange?.('loading');
        const { data, error } = await supabaseBrowser.rpc("get_user_daily_performance", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;
        const dailyPerformance = new DailyPerformanceModel(data.user_daily_performance);

        if (data.status === "PerformanceStatus.success") {
          set(dailyPerformance);
          onStateChange?.('data');
          return;
        }
          onStateChange?.("none");
      } catch (err) {
        console.error("[HomePerformance] demand error:", err);
        onStateChange?.('error');
      }
    });
  }, [lang, userData, demandPerformanceData]);

  useEffect(() => {
      if(performanceData){
          onStateChange?.('data');
      }else{
         onStateChange?.('none');
      }
  }, [performanceData]);

  if (!performanceData) return null;


  // The last 24 hours (get_user_daily_performance): quizzes finished and coins won, as whole
  // numbers (5.4b: it read "0K", and its arrows went nowhere).
  return (
    <section className={styles.section} aria-labelledby="home-day">
      <h2 id="home-day" className={styles.title}>{t('home_day_title')}</h2>
      <div className={styles.figures}>
        <div className={styles.figure}>
          <span className={styles.figureLabel}>{t('home_day_quizzes')}</span>
          <span className={styles.figureValue}>{performanceData.dailyPerformanceQuiz.toLocaleString(lang)}</span>
        </div>
        <div className={styles.figure}>
          <span className={styles.figureLabel}>{t('home_day_coins')}</span>
          <span className={styles.figureValue}>{Math.round(performanceData.dailyPerformanceEarnings).toLocaleString(lang)}</span>
        </div>
      </div>
    </section>
  );
}
