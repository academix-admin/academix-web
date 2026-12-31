'use client';

import { useEffect, useRef } from 'react';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { dialogLayout } from '@/styles/dialog-layout';
import styles from './TodaysFact.module.css';
import { dayKept } from '@/lib/stacks/effects';

/**
 * The fact of the day (owner, 22 Dec 2026): the streak's daily tap opens a short fact, not a bare
 * "tap to reveal". The same fact for everyone on a day (get_daily_fact, _streak_02); Academix's own
 * facts, never a quiz answer. One key, one hook: `useDailyFact`.
 */
export type DailyFact = { number: number; text: string; topic: string; date: string };

export function useDailyFact() {
  const { lang } = useLanguage();
  return useDemandState<DailyFact | null>(null, { key: 'dailyFact', scope: 'secondary_flow', deps: [lang] });
}

/** The overlay: a topic chip, the fact, and Got it. `open()` loads the fact if it is not here yet. */
export function useTodaysFact(streakLine?: string | null) {
  const { t, lang } = useLanguage();
  const [fact, demandFact] = useDailyFact();
  const dialog = useDialog();

  const load = () => demandFact(async ({ set }) => {
    const { data, error } = await supabaseBrowser.rpc('get_daily_fact', { p_locale: lang });
    if (!error && data?.status === 'DailyFact.ready') {
      set({ number: data.daily_fact_number, text: data.daily_fact_text, topic: data.daily_fact_topic, date: data.daily_fact_date });
    }
  });

  const view = (
    <dialog.DialogViewer
      historyRoute="todays-fact"
      title={t('tf_title')}
      buttons={[{ text: t('tf_got_it'), variant: 'primary', onClick: () => dialog.close() }]}
      showCancel={false}
      closeOnBackdrop
      layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '440px', borderRadius: '18px' }}
    />
  );

  const open = () => {
    load();
    dialog.open(<FactBody fact={fact} streakLine={streakLine ?? null} />);
  };
  return { open, view, fact };
}

function FactBody({ fact, streakLine }: { fact: DailyFact | null; streakLine: string | null }) {
  const { t } = useLanguage();
  const [live] = useDailyFact();
  const f = live ?? fact;
  return (
    <div className={styles.body}>
      <span className={styles.bulb} aria-hidden="true">
        <svg width="28" height="28" viewBox="0 0 24 24"><path d="M9 18h6M10 21h4M12 3a6 6 0 0 0-3.6 10.8c.6.5 1 1.2 1 2V16h5.2v-.2c0-.8.4-1.5 1-2A6 6 0 0 0 12 3z" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </span>
      {f ? (
        <>
          {f.topic && <span className={styles.topic}>{f.topic}</span>}
          <p className={styles.text}>{f.text}</p>
        </>
      ) : (
        <p className={styles.loading}>{t('loading')}</p>
      )}
      {streakLine && <p className={styles.streak}>{streakLine}</p>}
    </div>
  );
}

/**
 * Any visit keeps the day (owner, 22 Dec 2026: "any practice counts, any quiz play, or something
 * that showed we visited the app that day"): once a day, when the app opens or comes back on a new
 * day, the streak is saved for today (claim_user_streaks is safe to call again: it answers
 * "existing"). No timer. Rewards re-reads its streak when it comes back into view.
 */
export function DailyCheckIn() {
  const { lang } = useLanguage();
  const { userData } = useUserData();
  const busy = useRef(false);

  useEffect(() => {
    const userId = userData?.usersId;
    if (!userId) return;
    const key = `ax-checkin:${userId}`;
    // The server's day. By the phone's own, a visit between midnight and 1am in Lagos marked the new day done while the server kept the old one.
    const today = () => new Date().toISOString().slice(0, 10);
    const checkIn = async () => {
      if (busy.current || document.hidden) return;
      let last: string | null = null;
      try { last = localStorage.getItem(key); } catch { /* private mode: check in anyway */ }
      if (last === today()) return;
      busy.current = true;
      try {
        const { data, error } = await supabaseBrowser.rpc('claim_user_streaks', { p_locale: lang });
        if (!error && (data?.status === 'StreaksReward.success' || data?.status === 'StreaksReward.existing')) {
          try { localStorage.setItem(key, today()); } catch { /* fine */ }
          if (data.status === 'StreaksReward.success') dayKept();
        }
      } finally {
        busy.current = false;
      }
    };
    void checkIn();
    const onVisible = () => { if (!document.hidden) void checkIn(); };
    document.addEventListener('visibilitychange', onVisible);
    return () => document.removeEventListener('visibilitychange', onVisible);
  }, [userData?.usersId, lang]);

  return null;
}
