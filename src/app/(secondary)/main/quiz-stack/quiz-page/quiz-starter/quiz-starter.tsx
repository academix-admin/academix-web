'use client';

import { useEffect, useState, useCallback } from 'react';
import styles from './quiz-starter.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { useTimelapseManager, TimelapseType } from '@/lib/managers/TimelapseManager';
import { countdown, reached } from '../pool-status';

interface QuizStarterProps {
  title: string;
  /** The game in words ("1v1 · 300 to enter · 10 questions"). */
  facts: string;
  status: string;
  jobEndAt?: string;
  isLoading: boolean;
  onContinueClick: () => void;
}

/**
 * The sheet that opens as your quiz is about to start (5.4c): the topic and the game, one clock with
 * what it is counting to, and Play now, which opens the moment play does. The old version is in
 * _unused/academix-web/active-quiz-v1.
 */
export default function QuizStarter({ title, facts, status, jobEndAt, isLoading, onContinueClick }: QuizStarterProps) {
  const { t } = useLanguage();
  const [remaining, setRemaining] = useState(0);
  const timelapseManager = useTimelapseManager();

  const handleTimeUpdate = useCallback((ms: number) => setRemaining(Math.floor(ms / 1000)), []);

  useEffect(() => {
    if (!timelapseManager.current || !jobEndAt) return;
    const endTime = new Date(jobEndAt);
    const startTime = new Date();
    if (endTime <= startTime) {
      setRemaining(0);
      return;
    }
    try {
      if (timelapseManager.current.isTimerInitialized) timelapseManager.current.reset();
      timelapseManager.current.setupLapse(startTime, endTime, TimelapseType.second);
      timelapseManager.current.addListener(handleTimeUpdate);
      timelapseManager.current.start();
      return () => {
        timelapseManager.current?.removeListener(handleTimeUpdate);
        timelapseManager.current?.pause();
      };
    } catch (error) {
      console.error('Quiz timer error:', error);
    }
  }, [jobEndAt, status, handleTimeUpdate]);

  const ended = reached(jobEndAt);
  const canPlay = (status === 'PoolJob.pool_period' && !ended) || (status === 'PoolJob.start_pool' && ended);

  // What the clock counts to, in words. When the start has passed there is nothing left to count.
  const label = (() => {
    switch (status) {
      case 'PoolJob.start_pool': return ended ? t('qs_started') : t('qs_starts_in');
      case 'PoolJob.pool_period': return ended ? t('qs_closed') : t('qs_time_left');
      case 'PoolJob.pool_ended': return t('qs_closed');
      default: return t('qs_waiting');
    }
  })();
  const showClock = !ended && status !== 'PoolJob.pool_ended';

  return (
    <div className={styles.sheet}>
      <h2 className={styles.title}>{title}</h2>
      {facts && <p className={styles.facts}>{facts}</p>}
      <div className={styles.clock} role="timer" aria-live="polite">
        <span className={styles.label}>{label}</span>
        {showClock && <span className={styles.value}>{countdown(remaining)}</span>}
      </div>
      <button type="button" className={styles.play} onClick={onContinueClick} disabled={!canPlay || isLoading}>
        {isLoading ? <span className={styles.spinner} aria-label={t('loading')} /> : t('qs_play')}
      </button>
      {!canPlay && status === 'PoolJob.start_pool' && <p className={styles.hint}>{t('qs_hint')}</p>}
    </div>
  );
}
