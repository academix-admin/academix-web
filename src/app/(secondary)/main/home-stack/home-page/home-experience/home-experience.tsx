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
import { useNav } from '@academix-admin/navigation-stack';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';

export default function HomeExperience({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const { userData, userData$ } = useUserData();
  const nav = useNav();
  const [copied, setCopied] = useState(false);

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
        onStateChange?.('error');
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
  // Owner, 22 Dec: the play credit each level gives, in the level card. A credit you can still use,
  // else what the next level pays.
  const credit = userEngagement.userEngagementLevelCredit;
  const usable = credit && credit.code && !credit.used && !credit.expired ? credit : null;
  const nextCredit = userEngagement.userEngagementNextLevelCredit;
  const money = (n: number) => n.toLocaleString(lang, { maximumFractionDigits: 2 });
  const copyCode = async (code: string) => {
    try { await navigator.clipboard.writeText(code); setCopied(true); setTimeout(() => setCopied(false), 2000); } catch { /* the code stays on screen to type */ }
  };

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
        {usable ? (
          <div className={styles.credit}>
            <div className={styles.creditTop}>
              <span className={styles.creditAmount}><CurrencySymbol size={15} /> {money(usable.amount)}</span>
              <span className={styles.creditWords}>
                <span className={styles.creditTitle}>{t('hl_credit_title', { level: String(usable.level) })}</span>
                {usable.expires && (
                  <span className={styles.creditNote}>
                    {t('hl_credit_use_by', { date: new Date(usable.expires).toLocaleDateString(lang, { weekday: 'short', day: 'numeric', month: 'short' }) })}
                  </span>
                )}
              </span>
            </div>
            <div className={styles.creditCode}>
              <span className={styles.creditCodeValue}>{usable.code}</span>
              <button type="button" className={styles.creditCopy} onClick={() => void copyCode(usable.code!)}>
                {copied ? t('hl_copied') : t('vtx_copy')}
              </button>
              <button type="button" className={styles.creditPlay} onClick={() => void nav.goToGroupId('quiz-stack')}>
                {t('hl_credit_play')}
              </button>
            </div>
          </div>
        ) : nextCredit ? (
          <p className={styles.creditNext}>
            {t('hl_next_credit', { level: String(progress.nextEngagementLevelsId), amount: money(nextCredit) })}
          </p>
        ) : null}
      </div>
    </section>
  );
}
