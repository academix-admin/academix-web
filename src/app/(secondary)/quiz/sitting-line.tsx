'use client';

import { useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './[poolsId]/page.module.css';

/**
 * The sitting on the result (ACADEMIX_PLAN 5.4d step 4): games finished today and, while this sign-in's
 * sitting is live (_quiz_05), how many more can be joined without the PIN and until when. Read fresh
 * after every game (`my_sitting`, _quiz_07); says nothing when it cannot be read.
 */

type Sitting = { played: number; left: number; endsAt: string | null } | null;
const KEY = 'my-sitting';

export default function SittingLine() {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const [sitting, demand] = useDemandState<Sitting>(null, { key: KEY, scope: 'secondary_flow', deps: [KEY, lang] });

  useEffect(() => {
    if (!userData) return;
    StateStack.core.resetDemand('secondary_flow', KEY);
    demand(async ({ set }) => {
      const dayStart = new Date(); dayStart.setHours(0, 0, 0, 0);
      const { data, error } = await supabaseBrowser.rpc('my_sitting', { p_locale: lang, p_day_start: dayStart.toISOString() });
      if (error || data?.status !== 'Sitting.ok') return;
      set({ played: Number(data.played_today ?? 0), left: Number(data.sitting?.games_left ?? 0), endsAt: data.sitting?.ends_at ?? null });
    });
  }, [userData, lang, demand]);

  if (!sitting || sitting.played < 1) return null;
  const played = t(sitting.played === 1 ? 'qs_played_one' : 'qs_played', { n: String(sitting.played) });
  const until = sitting.endsAt ? new Date(sitting.endsAt).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' }) : '';
  return (
    <p className={styles.sitting}>
      {played}
      {sitting.left > 0 && <> {t(sitting.left === 1 ? 'qs_left_one' : 'qs_left', { n: String(sitting.left), time: until })}</>}
    </p>
  );
}
