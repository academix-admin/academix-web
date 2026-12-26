'use client';

import { useCallback, useEffect } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './question-bank.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * The launch question bank (ACADEMIX_PLAN Part IX §4, _bank_01; owner 23 Dec 2026: Mixed topics, Spot-check), for
 * administrators (bank_overview checks the role). Every topic with how many questions passed the two blind judges,
 * against its target, and what is left for a person to check: one in ten (the sample), or every question once a
 * sample had a rejection. Tap a topic to check it.
 */

export type BankTopic = {
  id: string; name: string; group: 'school' | 'nigeria' | 'general'; target: number; review: 'sample' | 'full' | 'approved';
  drafted: number; passed: number; sample: number; to_review: number; rejected: number;
};
type Loaded = { topics: BankTopic[] } | 'denied' | 'failed' | null;
export const BANK_KEY = 'question-bank-overview';
const GROUPS = ['school', 'nigeria', 'general'] as const;

export function useBankOverview() {
  const { userData } = useUserData();
  const [state, demand] = useDemandState<Loaded>(null, { key: BANK_KEY, scope: 'secondary_flow' });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('bank_overview');
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Bank.not_allowed') { set('denied'); return; }
      set({ topics: (data?.topics ?? []) as BankTopic[] });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', BANK_KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  return { state, reload };
}

export default function QuestionBank() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('bk_title'));
  const { state, reload } = useBankOverview();
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const topics = state && typeof state === 'object' ? state.topics : null;
  const n = (v: number) => v.toLocaleString(lang);
  const ready = topics ? topics.reduce((s, x) => s + Math.min(x.passed, x.target), 0) : 0;
  const target = topics ? topics.reduce((s, x) => s + x.target, 0) : 0;
  const toCheck = topics ? topics.reduce((s, x) => s + x.to_review, 0) : 0;
  const approved = topics ? topics.filter((x) => x.review === 'approved').length : 0;

  return (
    <Scaffold appBar={<Header title={t('bk_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {state === 'failed' && (
          <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
        )}
        {topics && topics.length === 0 && <p className={styles.state}>{t('bk_empty')}</p>}

        {topics && topics.length > 0 && (
          <>
            <section className={styles.hero} aria-label={t('bk_ready')}>
              <p className={styles.big}>{n(ready)}</p>
              <div className={styles.heroWords}>
                <p className={styles.heroLabel}>{t('bk_ready_of', { target: n(target) })}</p>
                <p className={styles.sub}>{t('bk_summary', { approved: String(approved), topics: String(topics.length), check: n(toCheck) })}</p>
              </div>
              <div className={styles.meter} aria-hidden="true"><span style={{ width: `${target ? Math.min(100, (ready / target) * 100) : 0}%` }} /></div>
            </section>

            {GROUPS.map((g) => {
              const list = topics.filter((x) => x.group === g);
              if (!list.length) return null;
              return (
                <section key={g} className={styles.group}>
                  <h2 className={styles.h2}>{t(`bk_group_${g}`)}</h2>
                  <ul className={styles.list}>
                    {list.map((x) => (
                      <li key={x.id}>
                        <button type="button" className={styles.row} onClick={() => nav.push('question_bank_review', { topicId: x.id })}>
                          <span className={styles.who}>
                            <span className={styles.name}>{x.name}</span>
                            <span className={styles.sub}>{t('bk_row', { ready: n(Math.min(x.passed, x.target)), target: n(x.target), drafted: n(x.drafted) })}</span>
                          </span>
                          <span className={`${styles.chip} ${x.review === 'approved' ? styles.chipGood : x.review === 'full' ? styles.chipWarn : ''}`}>
                            {x.review === 'approved' ? t('bk_state_approved') : t(x.review === 'full' ? 'bk_state_full' : 'bk_state_sample', { n: n(x.to_review) })}
                          </span>
                        </button>
                      </li>
                    ))}
                  </ul>
                </section>
              );
            })}
          </>
        )}
      </div>
    </Scaffold>
  );
}
