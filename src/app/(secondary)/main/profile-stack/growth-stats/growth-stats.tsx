'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { Avatar } from '@academix-admin/avatar';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './growth-stats.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * Growth (owner, 23 Dec 2026: "every 100 person brings at least 2... starting from me and my team"), for
 * administrators (growth_stats checks the role). New accounts that came through someone, per 100 active
 * players, against the goal of 2; guests who tried a feature and how many signed up; the people bringing
 * the most. One list on the page.
 */

const GOAL = 2;
const PERIODS = [7, 30, 90] as const;
type Person = { users_names?: string; users_username?: string; users_image?: string | null } | null;
type Stats = {
  days: number; active: number; new_accounts: number; invited: number; per_100: number;
  guests: number; guests_signed_up: number; top: { who: Person; brought: number; played: number }[];
};
type Loaded = Stats | 'denied' | 'failed' | null;

export default function GrowthStats() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('gr_title'));
  const [days, setDays] = useState<number>(30);
  const [all, setAll] = useState(false);
  const key = `growth-stats-${days}`;
  const [state, demand] = useDemandState<Loaded>(null, { key, scope: 'secondary_flow', deps: [days] });

  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('growth_stats', { p_days: days });
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Growth.not_allowed') { set('denied'); return; }
      set(data as Stats);
    });
  }, [demand, days]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [load, key]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const s = state && typeof state === 'object' ? state : null;
  const n = (v: number) => v.toLocaleString(lang);
  const top = s ? (all ? s.top : s.top.slice(0, 10)) : [];
  const meets = s ? s.per_100 >= GOAL : false;

  return (
    <Scaffold appBar={<Header title={t('gr_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <div className={styles.tabs} role="tablist" aria-label={t('gr_period')}>
          {PERIODS.map((d) => (
            <button key={d} type="button" role="tab" aria-selected={days === d} className={days === d ? styles.tabOn : styles.tab}
              onClick={() => { setDays(d); setAll(false); }}>{t('gr_days', { n: String(d) })}</button>
          ))}
        </div>

        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {state === 'failed' && (
          <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
        )}

        {s && (
          <>
            <section className={styles.hero} aria-label={t('gr_per_100')}>
              <p className={styles.big}>{s.per_100.toLocaleString(lang, { maximumFractionDigits: 1 })}</p>
              <div className={styles.heroWords}>
                <p className={styles.heroLabel}>{t('gr_per_100')}</p>
                <p className={meets ? styles.good : styles.short}>{t(meets ? 'gr_goal_met' : 'gr_goal', { goal: String(GOAL) })}</p>
              </div>
              <div className={styles.meter} aria-hidden="true">
                <span style={{ width: `${Math.min(100, (s.per_100 / GOAL) * 100)}%` }} className={meets ? styles.fillGood : styles.fill} />
              </div>
            </section>

            <dl className={styles.facts}>
              <div><dt>{t('gr_active')}</dt><dd>{n(s.active)}</dd></div>
              <div><dt>{t('gr_new')}</dt><dd>{n(s.new_accounts)}</dd></div>
              <div><dt>{t('gr_invited')}</dt><dd>{n(s.invited)}</dd></div>
              <div><dt>{t('gr_guests')}</dt><dd>{t('gr_guests_value', { signed: n(s.guests_signed_up), tried: n(s.guests) })}</dd></div>
            </dl>

            <h2 className={styles.h2}>{t('gr_top')}</h2>
            {s.top.length === 0 ? <p className={styles.state}>{t('gr_top_empty')}</p> : (
              <ol className={styles.list}>
                {top.map((r, i) => (
                  <li key={(r.who?.users_username ?? '') + i} className={styles.row}>
                    <span className={styles.place}>{i + 1}</span>
                    <Avatar src={r.who?.users_image ?? undefined} name={r.who?.users_names ?? ''} size={36} />
                    <span className={styles.who}>
                      <span className={styles.name}>{r.who?.users_names || r.who?.users_username}</span>
                      <span className={styles.sub}>{t('gr_played', { n: n(r.played) })}</span>
                    </span>
                    <span className={styles.count}>{n(r.brought)}</span>
                  </li>
                ))}
              </ol>
            )}
            {s.top.length > 10 && !all && <button type="button" className={styles.quiet} onClick={() => setAll(true)}>{t('sg_show_all')}</button>}
          </>
        )}
      </div>
    </Scaffold>
  );
}
