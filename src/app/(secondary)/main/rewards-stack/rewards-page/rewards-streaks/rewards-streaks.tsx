'use client';

import { InfoIcon } from '@/components/HeaderIcons/HeaderIcons';
import React from 'react';
import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import bright from '@/styles/bright.module.css';
import styles from './rewards-streaks.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BackendDailyStreaksModel } from '@/models/daily-streaks';
import { DailyStreaksModel } from '@/models/daily-streaks';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useAcademixRatio } from '@/lib/stacks/academix-ratio-stack';
import { useNav } from "@academix-admin/navigation-stack";
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { CheckIcon, ClipboardIcon, CloseIcon, LockIcon } from '@/components/Icons/Icons';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';

import { dialogLayout } from '@/styles/dialog-layout';
import { useTodaysFact } from '@/components/TodaysFact/TodaysFact';
import { usePageLifecycle } from '@academix-admin/navigation-stack';

// Types
type DayIndex = 'none' | 'checked' | 'missed' | 'inProcess';

interface DayStatus {
  day: string;
  index: DayIndex;
}

interface DaysRowProps {
  days: DailyStreaksModel[];
  currentIndex: number;
  isContainerOpen: boolean;
  onDayClick: (index: number, open: boolean) => void;
}

interface RewardViewProps {
  streak: DailyStreaksModel;
  onClaim: (dateNumber: number) => Promise<void>;
  isClaiming: boolean;
  claimingDate?: number;
}

// Utility function to get day number
const getDateNumber = (): number => {
  const number = new Date().getDay() + 1;
  return number > 7 ? 1 : number;
};

// DaysRow Component
const DaysRow: React.FC<DaysRowProps> = ({ days, currentIndex, isContainerOpen, onDayClick }) => {
  const { t } = useLanguage();

  const shortDayMap: Record<number, string> = {
    1: t('sun_short'), // Sunday
    2: t('mon_short'), // Monday
    3: t('tue_short'), // Tuesday
    4: t('wed_short'), // Wednesday
    5: t('thu_short'), // Thursday
    6: t('fri_short'), // Friday
    7: t('sat_short'), // Saturday
  };

  const getColor = (streak: DailyStreaksModel): string => {
    if (streak.dailyStreaksStatus === 'future') {
      return 'transparent';
    }
    return 'transparent';
  };

  const getWidget = (streak: DailyStreaksModel, size: number): React.JSX.Element => {
    const isToday = streak.dailyStreaksStatus === 'today' && !streak.dailyStreaksCreatedAt;
    const isSaved = !!streak.dailyStreaksCreatedAt;
    const isMissed = streak.dailyStreaksStatus === 'missed';
    const isFuture = streak.dailyStreaksStatus === 'future';


    if (isToday) {
      return (
        <div
          style={{
            height: size,
            width: size,
            borderRadius: '50%',
            backgroundColor: 'currentColor'
          }}
        />
      );
    }

    if (isMissed) {
      return (
        <span style={{ color: 'currentColor', display: 'inline-flex' }}><CloseIcon size={size * 1.25} /></span>
      );
    }

    if (isFuture) {
      return (
        <span style={{ color: 'currentColor', display: 'inline-flex' }}><LockIcon size={size * 1.1} /></span>
      );
    }

    if (isSaved) {
      return (
        <span style={{ color: 'currentColor', display: 'inline-flex' }}><CheckIcon size={size * 1.25} /></span>
      );
    }

    return <></>;
  };

  return (
    <div className={styles.daysRow}>
      {days.map((dailyModel, index) => {
        const dayName =
          shortDayMap[dailyModel.dailyStreaksDateNumber] ||
          "Err";
        const isActive = currentIndex === index && isContainerOpen;

        return (
          <div
            key={index}
            className={`${styles.dayItem} ${isActive ? styles.activeDay : ''}`}
            onClick={() => onDayClick(index, !isContainerOpen)}
            style={{ width: `${100 / days.length}%` }}
          >
            <div className={styles.dayContent}>
              <div className={styles.dayName}>{dayName}</div>
              <div
                className={`${styles.dayCircle} ${
                  dailyModel.dailyStreaksCreatedAt ? styles.daySaved
                    : dailyModel.dailyStreaksStatus === 'today' ? styles.dayToday
                      : dailyModel.dailyStreaksStatus === 'missed' ? styles.dayMissed
                        : styles.dayFuture
                }`}
              >
                {getWidget(dailyModel, 12)}
              </div>
            </div>
          </div>
        );
      })}
    </div>
  );
};

// RewardView Component
const RewardView: React.FC<RewardViewProps> = ({ streak, onClaim, isClaiming, claimingDate }) => {
  const { t } = useLanguage();
  const { showToast, ToastComponent } = useTopViewer();
  const isToday = streak.dailyStreaksStatus === 'today' && !streak.dailyStreaksCreatedAt;
  const isSaved = !!streak.dailyStreaksCreatedAt;
  const isMissed = streak.dailyStreaksStatus === 'missed';
  const isFuture = streak.dailyStreaksStatus === 'future';

  const handleCopy = async () => {
    try {
      await copyToClipboard(streak.rewardRedeemCodeModel!.value!);
      showToast(t('code_copied') || 'Code copied to clipboard', 'success');
    } catch (err) {
      console.error('Failed to copy:', err);
      showToast(t('copy_failed') || 'Failed to copy code', 'error');
    }
  };

  if (isToday) {
    const isCurrentlyClaiming = isClaiming && claimingDate === streak.dailyStreaksDateNumber;

    return (
      <>
        <ToastComponent />
        <button
          className={styles.claimButton}
          onClick={() => onClaim(streak.dailyStreaksDateNumber)}
          disabled={isCurrentlyClaiming}
        >
          {isCurrentlyClaiming ? (
            <div className={styles.loadingSpinner}></div>
          ) : (
            t('tf_see')
          )}
        </button>
      </>
    );
  }

  if (isMissed) {
    return (
      <>
        <ToastComponent />
        <div className={styles.missedReward}>
          {t('missed_text')}
        </div>
      </>
    );
  }

  if (isFuture) {
    return (
      <>
        <ToastComponent />
        <div className={styles.futureReward}>
          <LockIcon />
        </div>
      </>
    );
  }

  if (isSaved) {
    return (
      <>
        <ToastComponent />
        <div className={styles.claimedReward}>
          <div className={styles.rewardContent}>
            {streak.dailyStreaksAwarded > 0 && (
              <span className={styles.coinIcon}><CurrencySymbol size={16} /></span>
            )}
            <span className={styles.rewardAmount}>
              {streak.rewardRedeemCodeModel?.value
                ? new Intl.NumberFormat().format(streak.dailyStreaksAwarded)
                : t('streak_count', {
                  current: streak.dailyStreaksCount,
                  total: streak.dailyStreaksMax
                })
              }
            </span>
          </div>

          {streak.rewardRedeemCodeModel?.value && (
            <div className={styles.rewardCode}>
              {streak.rewardRedeemCodeModel.value}
            </div>
          )}

          {streak.rewardRedeemCodeModel?.expires && (
            <div className={styles.rewardExpiry}>
              {t('expires')} {new Date(streak.rewardRedeemCodeModel.expires).toLocaleDateString()}
            </div>
          )}

          {streak.rewardRedeemCodeModel?.value && (
            <button
              className={styles.copyButton}
              onClick={handleCopy}
              aria-label={t('copy_text')}
            >
              <ClipboardIcon />
            </button>
          )}
        </div>
      </>
    );
  }

  return <ToastComponent />;
};

// Main Component
export default function RewardsStreaks({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();

  const [academixRatioData, demandAcademixRatio, setAcademixRatio] = useAcademixRatio(lang);
  const errorDialog = useDialog();

  const [dailyStreaks, demandDailyStreaks, setDailyStreaks] = useDemandState<DailyStreaksModel[]>(
    [],
    {
      key: "dailyStreaks",
      persist: true,
      //       ttl: 3600,
      scope: "secondary_flow",
      deps: [lang],
    }
  );

  const [currentIndex, setCurrentIndex] = useState(0);
  const [isContainerOpen, setIsContainerOpen] = useState(false);
  const [isClaiming, setIsClaiming] = useState(false);
  const [claimingDate, setClaimingDate] = useState<number>();
  // Owner, 22 Dec: the daily tap is today's fact; it also saves the day if a visit has not yet.
  const [streakLine, setStreakLine] = useState<string | null>(null);
  const todaysFact = useTodaysFact(streakLine);

  // Find initial index based on current day
  const findInitialIndex = useCallback(() => {
    if (!dailyStreaks.length) return 0;
    const todayNumber = getDateNumber();
    return dailyStreaks.findIndex(e => e.dailyStreaksDateNumber === todayNumber);
  }, [dailyStreaks]);

  useEffect(() => {
    setCurrentIndex(findInitialIndex());
  }, [dailyStreaks, findInitialIndex]);

  useEffect(() => {
    if (!userData) return;
    demandDailyStreaks(async ({ get, set }) => {
      onStateChange?.('loading');
      try {


        const { data, error } = await supabaseBrowser.rpc("get_user_streaks", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;

        const dailyStreaksData = (data || []).map((row: BackendDailyStreaksModel) => new DailyStreaksModel(row));

        if (dailyStreaksData.length > 0) {
          set(dailyStreaksData);
          onStateChange?.('data');
        }
      } catch (err) {
        console.error("[RewardsStreaks] demand error:", err);
        onStateChange?.('error');
      }
    });
  }, [lang, userData, demandDailyStreaks]);

  usePageLifecycle(nav, {
    onResume: () => {
      if (!userData) return;
      demandDailyStreaks(async ({ set }) => {
        const { data, error } = await supabaseBrowser.rpc('get_user_streaks', { p_locale: lang });
        if (!error && !data?.error && (data || []).length > 0) set((data as BackendDailyStreaksModel[]).map((row) => new DailyStreaksModel(row)));
      });
    },
  }, [userData, lang, demandDailyStreaks]);

  useEffect(() => {
    if (dailyStreaks && dailyStreaks.length > 0) {
      onStateChange?.('data');
    } else {
      onStateChange?.('none');
    }
  }, [dailyStreaks]);

  const handleDayClick = (index: number, open: boolean) => {
    if (open && !isContainerOpen) {
      setCurrentIndex(index);
      setIsContainerOpen(true);
    } else {
      setCurrentIndex(index);
    }
  };

  const handlePrev = () => {
    const newIndex = currentIndex - 1;
    if (newIndex < 0) {
      setCurrentIndex(dailyStreaks.length - 1);
    } else {
      setCurrentIndex(newIndex);
    }
  };

  const handleNext = () => {
    const newIndex = currentIndex + 1;
    if (newIndex >= dailyStreaks.length) {
      setCurrentIndex(0);
    } else {
      setCurrentIndex(newIndex);
    }
  };

  const handleToggleContainer = () => {
    const newState = !isContainerOpen;
    setIsContainerOpen(newState);

    if (!newState) {
      setCurrentIndex(findInitialIndex());
    }
  };

  const handleClaimDailyStreak = async (dateNumber: number) => {
    if (!userData) {
      errorDialog.open(<p>{t('error_occurred')}</p>);
      return;
    }
    setIsClaiming(true);
    setClaimingDate(dateNumber);

    try {

      const { data, error } = await supabaseBrowser.rpc("claim_user_streaks", {
        p_locale: lang,
      });

      if (error || data?.error) throw error || data.error;

      const streak = new DailyStreaksModel(data.daily_streaks_details);
      if (data.status === 'StreaksReward.success' && streak.dailyStreaksCount) {
        setStreakLine(t('tf_streak_saved', { n: String(streak.dailyStreaksCount) }));
      }
      todaysFact.open();
      if (data.daily_streaks_details) {
        let changed = false;
        setDailyStreaks(dailyStreaks.map(m => {
          if (m.dailyStreaksDateNumber === dateNumber) {
            changed = true;
            return streak;
          }
          return m;
        }));

        if (changed && data.status === "StreaksReward.success") {
          //perform something
          const { data, error } = await supabaseBrowser.rpc("get_user_academix_ratio", {
            p_locale: lang,
          });

          if (error || data?.error) return;

          const academixRatio = (data.academix_ratio as number | null)?.toFixed(2) || 0;

          if (data.status === "AcademixRatio.success") {
            setAcademixRatio(Number(academixRatio));
          }


        }
      }


    } catch (error) {
      console.error('Failed to claim daily streak:', error);
      errorDialog.open(<p>{t('error_occurred')}</p>);
    } finally {
      setIsClaiming(false);
      setClaimingDate(undefined);
    }
  };

  if (!dailyStreaks || dailyStreaks.length === 0) return null;

  const openRewardInfo = () => {
    nav.push('rewards_info', { sectionId: 'streaks' });
  }

  // Where the streak stands: the latest saved day's count, out of the streak's length.
  const saved = dailyStreaks.filter((d) => !!d.dailyStreaksCreatedAt);
  const streakNow = saved.reduce((m, d) => Math.max(m, d.dailyStreaksCount || 0), 0);
  const streakMax = dailyStreaks.reduce((m, d) => Math.max(m, d.dailyStreaksMax || 0), 0);
  const streakReward = dailyStreaks.find((d) => d.dailyStreaksReward !== null)?.dailyStreaksReward ?? null;
  const savedToday = dailyStreaks.some((d) => d.dailyStreaksStatus === 'today' && !!d.dailyStreaksCreatedAt);

  return (
    <div className={styles.dailyStreaksContainer}>
      <errorDialog.DialogViewer
        historyRoute="streaks-error"
        title={t('error_text')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
      <div className={styles.titleRow}>
        <h2 className={`${applyTheme(styles, 'dailyStreaksTitle')}`}>{t('streaks_text')}</h2>
        <button type="button" className={styles.infoButton} onClick={openRewardInfo} aria-label={t('st_how')}>
          <InfoIcon />
        </button>
      </div>

      <div className={`${styles.dailyStreaksSection} ${bright.green}`}>
        {/* Owner, 22 Dec: where you are in the streak and what it pays, at a glance. */}
        <div className={styles.progress}>
          <div className={styles.progressTop}>
            <span className={styles.progressDay}>
              {t('st_day', { n: String(streakNow), total: String(streakMax) })}
            </span>
            {streakReward !== null && streakReward > 0 && (
              <span className={styles.progressReward}>
                <CurrencySymbol size={14} /> {new Intl.NumberFormat().format(streakReward)} {t('st_credit')}
              </span>
            )}
          </div>
          <span className={styles.progressBar} aria-hidden="true">
            <i style={{ width: `${streakMax > 0 ? Math.min(100, (streakNow / streakMax) * 100) : 0}%` }} />
          </span>
          <div className={styles.progressFoot}>
            <span className={styles.progressNote}>
              {streakMax > 0 && streakNow >= streakMax ? t('st_done')
                : savedToday ? t('st_left', { n: String(Math.max(0, streakMax - streakNow)) })
                : t('st_tap_today')}
            </span>
            <button type="button" className={styles.factButton}
              onClick={() => { if (savedToday) todaysFact.open(); else void handleClaimDailyStreak(getDateNumber()); }}>
              <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18h6M10 21h4M12 3a6 6 0 0 0-3.6 10.8c.6.5 1 1.2 1 2V16h5.2v-.2c0-.8.4-1.5 1-2A6 6 0 0 0 12 3z" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              {t('tf_button')}
            </button>
          </div>
        </div>
        {todaysFact.view}
        <div className={styles.daysContainer}>
          <DaysRow
            days={dailyStreaks}
            currentIndex={currentIndex}
            isContainerOpen={isContainerOpen}
            onDayClick={handleDayClick}
          />
        </div>

        <div className={`${styles.rewardsContainer} ${isContainerOpen ? styles.open : ''}`}>
          <div className={styles.rewardsNavigation}>
            <button className={styles.navButton} onClick={handlePrev}>‹</button>

            <div className={styles.rewardView}>
              <RewardView
                streak={dailyStreaks[currentIndex]}
                onClaim={handleClaimDailyStreak}
                isClaiming={isClaiming}
                claimingDate={claimingDate}
              />
            </div>

            <button className={styles.navButton} onClick={handleNext}>›</button>
          </div>
        </div>

        <button type="button" className={styles.toggleButton} onClick={handleToggleContainer} aria-expanded={isContainerOpen}>
          <span>{isContainerOpen ? t('st_hide_day') : t('st_show_day')}</span>
          <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" className={isContainerOpen ? styles.chevUp : undefined}>
            <path d="M6 9l6 6 6-6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </button>
      </div>
    </div>
  );
}