'use client';

import { useCallback, useEffect, useState } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import actions from '@/styles/actions.module.css';
import styles from './earnings-work.module.css';

/**
 * What a contributor's work earns and how it is doing (ACADEMIX_PLAN Part VIII 11.3; _earn_01). Income
 * by source (questions you made or checked, prizes, invites) this month and in all, the last 12 weeks
 * as bars, the latest payments in words; then the work: questions live, waiting and sent back, how
 * often they were answered and answered right, and the most played ones. Server-read for the caller
 * (get_my_earnings, get_my_work); nothing here sends a user id. Before _earn_01 is live the panels
 * stay away rather than show an error.
 */
type Weekly = { week: string; questions: number; prizes: number; invites: number };
export type Earnings = {
  total: number; month: number;
  by_source: { questions: number; prizes: number; invites: number };
  weekly: Weekly[];
  latest: { source: 'questions' | 'prizes' | 'invites'; amount: number; at: string }[];
};
export type Work = {
  made: number; checked: number; live: number; waiting: number; sent_back: number;
  answers: number; right_rate: number | null; pools: number;
  top: { questions_id: string; text: unknown; answers: number; right_rate: number | null; made: boolean }[];
};
type Loaded<T> = { data: T | null; missing: boolean; error: boolean };

function useMine<T>(fn: 'get_my_earnings' | 'get_my_work', args: Record<string, unknown>, usersId: string) {
  const key = `${fn}:${usersId}`;
  const [state, demand] = useDemandState<Loaded<T>>({ data: null, missing: false, error: false }, { key, scope: 'secondary_flow', deps: [key] });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc(fn, args);
      if (error) {
        // PGRST202: the function isn't there yet (before _earn_01): say nothing rather than fail.
        set({ data: get().data, missing: error.code === 'PGRST202' || /Could not find the function/i.test(error.message), error: true });
        return;
      }
      set({ data: data as T, missing: false, error: false });
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [demand, fn]);
  useEffect(() => { load(); }, [load]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [key, load]);
  return { state, reload };
}

const money = (n: number) => (Number.isInteger(n) ? n.toLocaleString() : n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 }));
const pct = (r: number | null) => (r == null ? '–' : `${Math.round(r * 100)}%`);

export function EarningsPanel({ usersId }: { usersId: string }) {
  const { t, lang } = useLanguage();
  const { state, reload } = useMine<Earnings>('get_my_earnings', { p_weeks: 12 }, usersId);
  const [hover, setHover] = useState<number | null>(null);
  if (state.missing) return null;
  const e = state.data;
  if (!e) {
    return state.error ? (
      <section className={styles.card}>
        <p className={styles.note}>{t('error_occurred')} <button type="button" className={actions.link} onClick={reload}>{t('try_again')}</button></p>
      </section>
    ) : <section className={styles.card}><p className={styles.note}>{t('loading')}</p></section>;
  }
  const weekTotal = (w: Weekly) => w.questions + w.prizes + w.invites;
  const peak = Math.max(1, ...e.weekly.map(weekTotal));
  const sources: [string, number][] = [
    [t('earn_src_questions'), e.by_source.questions],
    [t('earn_src_prizes'), e.by_source.prizes],
    [t('earn_src_invites'), e.by_source.invites],
  ];
  const shown = hover != null ? e.weekly[hover] : null;
  return (
    <section className={styles.card} aria-labelledby="earn-title">
      <h2 id="earn-title" className={styles.title}>{t('earn_title')}</h2>
      <div className={styles.headline}>
        <div><p className={styles.big}>{money(e.month)}</p><p className={styles.label}>{t('earn_this_month')}</p></div>
        <div><p className={styles.mid}>{money(e.total)}</p><p className={styles.label}>{t('earn_all_time')}</p></div>
      </div>
      <dl className={styles.sources}>
        {sources.map(([label, v]) => (
          <div key={label}><dt>{label}</dt><dd>{money(v)}</dd></div>
        ))}
      </dl>

      {e.weekly.some((w) => weekTotal(w) > 0) ? (
        <>
      {/* The last 12 weeks: one bar a week (all sources), the week under the pointer in words. */}
      <div className={styles.chartHead}>
        <span className={styles.label}>{t('earn_weeks')}</span>
        <span className={styles.chartValue} aria-live="polite">
          {shown ? t('earn_week_value', { date: new Date(shown.week).toLocaleDateString(lang, { day: 'numeric', month: 'short' }), amount: money(weekTotal(shown)) }) : ''}
        </span>
      </div>
      <div className={styles.chart} role="img" aria-label={t('earn_weeks')} onMouseLeave={() => setHover(null)}>
        {e.weekly.map((w, i) => (
          <button
            key={w.week}
            type="button"
            className={styles.barHit}
            onMouseEnter={() => setHover(i)}
            onFocus={() => setHover(i)}
            onClick={() => setHover(i)}
            aria-label={t('earn_week_value', { date: w.week, amount: money(weekTotal(w)) })}
          >
            <span className={hover === i ? `${styles.bar} ${styles.barOn}` : styles.bar} style={{ height: `${Math.max(2, (weekTotal(w) / peak) * 100)}%` }} />
          </button>
        ))}
      </div>

        </>
      ) : (
        <p className={styles.note}>{t('earn_weeks_none')}</p>
      )}

      <h3 className={styles.sub}>{t('earn_latest')}</h3>
      {e.latest.length === 0 ? (
        <p className={styles.note}>{t('earn_none')}</p>
      ) : (
        <ul className={styles.rows}>
          {e.latest.slice(0, 5).map((l, i) => (
            <li key={i} className={styles.row}>
              <span>{t(`earn_row_${l.source}`)}</span>
              <span className={styles.when}>{new Date(l.at).toLocaleDateString(lang, { day: 'numeric', month: 'short' })}</span>
              <span className={styles.amount}>+{money(l.amount)}</span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function questionText(text: unknown, lang: string): string {
  if (typeof text === 'string') return text;
  if (text && typeof text === 'object') {
    const o = text as Record<string, unknown>;
    const v = o[lang] ?? o.en ?? o.default ?? Object.values(o)[0];
    return typeof v === 'string' ? v : '';
  }
  return '';
}

export function WorkPanel({ usersId }: { usersId: string }) {
  const { t, lang } = useLanguage();
  const { state } = useMine<Work>('get_my_work', {}, usersId);
  const w = state.data;
  if (state.missing || !w) return null;
  const figures: [string, string][] = [
    [t('work_live'), String(w.live)],
    [t('work_waiting'), String(w.waiting)],
    [t('work_sent_back'), String(w.sent_back)],
    [t('work_answered'), w.answers.toLocaleString()],
    [t('work_right'), pct(w.right_rate)],
    [t('work_checked'), String(w.checked)],
  ];
  return (
    <section className={styles.card} aria-labelledby="work-title">
      <h2 id="work-title" className={styles.title}>{t('work_title')}</h2>
      <dl className={styles.figures}>
        {figures.map(([label, v]) => <div key={label}><dd>{v}</dd><dt>{label}</dt></div>)}
      </dl>
      <h3 className={styles.sub}>{t('work_top')}</h3>
      {w.top.length === 0 ? (
        <p className={styles.note}>{t('work_none')}</p>
      ) : (
        <ol className={styles.rows}>
          {w.top.map((q) => (
            <li key={q.questions_id} className={styles.topRow}>
              <p className={styles.qText}>{questionText(q.text, lang) || t('work_question')}</p>
              <p className={styles.qMeta}>{t('work_top_meta', { n: q.answers.toLocaleString(), right: pct(q.right_rate) })}{q.made ? '' : ` · ${t('work_you_checked')}`}</p>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
