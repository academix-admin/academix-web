'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Avatar } from '@academix-admin/avatar';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { dialogLayout } from '@/styles/dialog-layout';
import styles from './answer-reports.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * Answer reports (ACADEMIX_PLAN 5.4e rule 4, owner 23 Dec 2026), for administrators (the server checks):
 * each reported question with its marked answer, explanation, source and every report. "Check the
 * cost" re-works every settled paid game that used it without the question; Uphold pulls it, pays
 * those top-ups from Academix and gives each reporter a 100-coin play credit; Dismiss closes the
 * reports and lifts a pause. Nobody gives a prize back. Not on a question you wrote, reviewed or
 * played in a paid game.
 */

type Person = { users_names?: string; users_username?: string; users_image?: string | null } | null;
type Reported = {
  questions_id: string; questions_text: string; topic: string | null; suspended: boolean;
  explanation: string | null; source: string | null; writer: Person; paid_games: number;
  options: { options_id: string; options_identity: string; correct: boolean }[];
  reports: { reason: string; note: string | null; at: string; in_game: boolean; by: Person }[];
};
type Preview = { games: number; players: number; total: number; held: number; reporters: number; credit: number };
type Loaded = { list: Reported[] } | 'denied' | 'failed' | null;

export default function AnswerReports() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('ar_title'));
  const key = 'answer-reports';
  const [state, demand] = useDemandState<Loaded>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const confirm = useDialog();
  const [previews, setPreviews] = useState<Record<string, Preview>>({});
  const [busy, setBusy] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [pending, setPending] = useState<{ q: Reported; decision: 'uphold' | 'dismiss' } | null>(null);

  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('answer_reports', { p_locale: lang });
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Report.not_allowed') { set('denied'); return; }
      set({ list: (data?.questions ?? []) as Reported[] });
    });
  }, [demand, lang]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const preview = async (q: Reported) => {
    setBusy(q.questions_id);
    const { data } = await supabaseBrowser.rpc('answer_report_preview', { p_locale: lang, p_questions_id: q.questions_id });
    setBusy(null);
    if (data?.status === 'Report.preview') setPreviews((p) => ({ ...p, [q.questions_id]: data as Preview }));
  };

  const ask = (q: Reported, decision: 'uphold' | 'dismiss') => {
    setPending({ q, decision });
    const pv = previews[q.questions_id];
    confirm.open(
      <p className={styles.confirmText}>
        {decision === 'dismiss'
          ? t('ar_confirm_dismiss')
          : t('ar_confirm_uphold', { coins: Math.round(pv?.total ?? 0).toLocaleString(lang), players: String(pv?.players ?? 0), reporters: String(q.reports.length) })}
      </p>,
    );
  };

  const decide = async () => {
    if (!pending) return;
    const { q, decision } = pending;
    confirm.close();
    setBusy(q.questions_id);
    setMessage(null);
    const { data, error } = await supabaseBrowser.rpc('answer_report_decide', { p_locale: lang, p_questions_id: q.questions_id, p_decision: decision, p_note: null });
    setBusy(null);
    const s = error ? 'error' : String(data?.status ?? 'error');
    setMessage(s === 'Report.upheld'
      ? t('ar_upheld', { coins: Math.round(Number(data.total ?? 0)).toLocaleString(lang), players: String(data.players_paid ?? 0), credits: String(data.credits ?? 0) })
      : t(`ar_result_${s.replace('Report.', '')}`));
    reload();
  };

  const name = (p: Person) => p?.users_username || p?.users_names || '';
  const list = state && typeof state === 'object' ? state.list : null;

  return (
    <Scaffold appBar={<Header title={t('ar_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <p className={styles.lead}>{t('ar_lead')}</p>
        {message && <p className={styles.message} role="status">{message}</p>}
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {state === 'failed' && (
          <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
        )}
        {list && list.length === 0 && <p className={styles.state}>{t('ar_empty')}</p>}
        {list && list.length > 0 && (
          <ul className={styles.list}>
            {list.map((q) => {
              const pv = previews[q.questions_id];
              return (
                <li key={q.questions_id} className={styles.card}>
                  <div className={styles.head}>
                    <span className={styles.topic}>{q.topic}</span>
                    {q.suspended && <span className={styles.paused}>{t('ar_paused')}</span>}
                  </div>
                  <p className={styles.question}>{q.questions_text}</p>
                  <ul className={styles.options}>
                    {q.options.map((o) => (
                      <li key={o.options_id} className={o.correct ? styles.marked : undefined}>
                        {o.options_identity}{o.correct ? ` (${t('ar_marked')})` : ''}
                      </li>
                    ))}
                  </ul>
                  <p className={styles.meta}>
                    {q.explanation ? q.explanation : t('qv_no_explanation')}
                    {q.source ? ` ${t('qv_source')} ${q.source}` : ''}
                  </p>
                  <p className={styles.meta}>{t('ar_writer', { who: name(q.writer) })} · {t('ar_games', { n: String(q.paid_games) })}</p>
                  <ul className={styles.reports}>
                    {q.reports.map((r, i) => (
                      <li key={i} className={styles.report}>
                        <Avatar src={r.by?.users_image} name={r.by?.users_names || r.by?.users_username} size={28} alt="" />
                        <span className={styles.reportWords}>
                          <span className={styles.reason}>{t(`ra_${r.reason.replace('Report.', '')}`)}</span>
                          {r.note && <span className={styles.noteText}>{r.note}</span>}
                          <span className={styles.meta}>{name(r.by)} · {new Date(r.at).toLocaleString(lang, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })}</span>
                        </span>
                      </li>
                    ))}
                  </ul>
                  {pv ? (
                    <p className={styles.cost}>
                      {t('ar_cost', { games: String(pv.games), players: String(pv.players), coins: Math.round(pv.total).toLocaleString(lang), reporters: String(pv.reporters) })}
                      {pv.held > 0 ? ` ${t('ar_cost_held', { n: String(pv.held) })}` : ''}
                    </p>
                  ) : (
                    <button type="button" className={styles.quiet} disabled={busy === q.questions_id} onClick={() => void preview(q)}>{t('ar_check_cost')}</button>
                  )}
                  <div className={styles.actions}>
                    <button type="button" className={styles.dismiss} disabled={busy === q.questions_id} onClick={() => ask(q, 'dismiss')}>{t('ar_dismiss')}</button>
                    <button type="button" className={styles.uphold} disabled={busy === q.questions_id || !pv} onClick={() => ask(q, 'uphold')}>{t('ar_uphold')}</button>
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </div>
      <confirm.DialogViewer
        historyRoute="answer-report-confirm"
        title={pending?.decision === 'dismiss' ? t('ar_dismiss') : t('ar_uphold')}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => confirm.close() },
          pending?.decision === 'dismiss'
            ? { text: t('ar_dismiss'), variant: 'primary', onClick: () => void decide() }
            : { text: t('ar_uphold'), variant: 'danger', onClick: () => void decide() },
        ]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '440px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
