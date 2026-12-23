'use client';

import { useCallback, useEffect, useState } from 'react';
import { ChoiceChips, TextInput } from '@academix-admin/forms';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './share-reward.module.css';

/**
 * Rewards on a shared or group quiz (ACADEMIX_PLAN 5.4j, §10.2, owner 23 Dec 2026: "cash reward or funded
 * play credit"). `ShareRewardLine` shows what a quiz pays and whether you won (everyone, before they play
 * too). `ShareRewardForm` lets the host put the reward up right after publishing (before anyone plays):
 * cash or play credit, an amount each, the number of winners and a pass mark, with the cost first.
 */

type Status = { status: string; kind?: 'cash' | 'credit'; amount_each?: number; winners?: number; pass_pct?: number; left?: number; closed?: boolean;
  you?: { place: number; status: string; paid_as: string | null } | null };
type T = (key: string, vars?: Record<string, string | number>) => string;
const money = (n: number, lang: string) => new Intl.NumberFormat(lang, { maximumFractionDigits: 0 }).format(n);

export function ShareRewardLine({ code, t, lang, refresh = 0 }: { code: string; t: T; lang: string; refresh?: number }) {
  const [s, demand] = useDemandState<Status | null>(null, { key: `share-reward:${code}:${refresh}`, scope: 'public_flow', persist: false });
  useEffect(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('share_reward_status', { p_code: code });
      if (!error && data?.status === 'Reward.ok') set(data as Status);
    });
  }, [demand, code]);
  if (!s) return null;
  const each = `${money(s.amount_each ?? 0, lang)}`;
  const won = s.you;
  return (
    <div className={styles.line} role="status">
      <span className={styles.title}>
        {t(s.kind === 'cash' ? 'srw_line_cash' : 'srw_line_credit', { each, n: String(s.winners ?? 0), pass: String(s.pass_pct ?? 0) })}
      </span>
      <span className={styles.sub}>
        {won
          ? won.status === 'paid'
            ? t(won.paid_as === 'cash' ? 'srw_won_cash' : 'srw_won_credit', { each, place: String(won.place) })
            : won.status === 'pending' ? t('srw_won_pending', { place: String(won.place) })
            : won.status === 'expired' ? t('srw_won_expired') : t('srw_won_failed')
          : s.closed || (s.left ?? 0) === 0 ? t('srw_none_left') : t('srw_left', { n: String(s.left ?? 0) })}
      </span>
    </div>
  );
}

export function ShareRewardForm({ quizId, t, lang, onDone }: { quizId: string; t: T; lang: string; onDone?: () => void }) {
  const [kind, setKind] = useState<'cash' | 'credit'>('cash');
  const [each, setEach] = useState('500');
  const [winners, setWinners] = useState('10');
  const [pass, setPass] = useState<number>(80);
  const [quote, setQuote] = useState<{ total: number; fee: number; first_free: boolean; balance: number } | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(null);
  const [done, setDone] = useState(false);
  const e = Math.floor(Number(each) || 0), w = Math.floor(Number(winners) || 0);

  const readQuote = useCallback(async () => {
    if (e < 50 || w < 1) { setQuote(null); return; }
    const { data } = await supabaseBrowser.rpc('share_reward_quote', { p_amount_each: e, p_winners: w });
    if (data?.status === 'Reward.quote') setQuote({ total: Number(data.total), fee: Number(data.fee), first_free: !!data.first_free, balance: Number(data.balance) });
  }, [e, w]);
  useEffect(() => { const id = window.setTimeout(() => { void readQuote(); }, 300); return () => window.clearTimeout(id); }, [readQuote]);

  const fund = async () => {
    setMessage(null);
    if (e < 50) { setMessage({ text: t('srw_min'), good: false }); return; }
    if (w < 1 || w > 500) { setMessage({ text: t('srw_winners_range'), good: false }); return; }
    setBusy(true);
    const { data, error } = await supabaseBrowser.rpc('share_reward_fund', { p_quiz_id: quizId, p_kind: kind, p_amount_each: e, p_winners: w, p_pass_pct: pass });
    setBusy(false);
    const s = error ? 'error' : String(data?.status ?? 'error');
    if (s === 'Reward.funded') { setDone(true); setMessage({ text: t('srw_funded', { total: money(Number(data.total), lang), fee: money(Number(data.fee), lang) }), good: true }); onDone?.(); return; }
    setMessage({ text: t(s === 'Reward.short' ? 'srw_short' : s === 'Reward.too_late' ? 'srw_too_late' : s === 'Reward.already' ? 'srw_already' : 'srw_failed'), good: false });
  };

  if (done && message) return <p className={styles.good} role="status">{message.text}</p>;
  const chips = { root: styles.chipsRoot, label: styles.label, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };
  return (
    <form className={styles.form} onSubmit={(ev) => { ev.preventDefault(); void fund(); }}>
      <h3 className={styles.h3}>{t('srw_title')}</h3>
      <p className={styles.sub}>{t('srw_lead')}</p>
      <ChoiceChips<'cash' | 'credit'> label={t('srw_kind')} options={[{ value: 'cash', label: t('srw_cash') }, { value: 'credit', label: t('srw_credit') }]}
        value={kind} onChange={setKind} classNames={chips} />
      <div className={styles.grid}>
        <TextInput id="srw-each" name="srw-each" label={t('srw_each')} value={each} onChange={setEach} keyboardType="numeric" classNames={authFieldClasses('default')} />
        <TextInput id="srw-winners" name="srw-winners" label={t('srw_winners')} value={winners} onChange={setWinners} keyboardType="numeric" classNames={authFieldClasses('default')} />
      </div>
      <ChoiceChips<number> label={t('srw_pass')} options={[60, 80, 100].map((p) => ({ value: p, label: `${p}%` }))} value={pass} onChange={setPass} classNames={chips} />
      {quote && (
        <p className={styles.quote}>
          {t('srw_quote', { total: money(quote.total, lang), fee: money(quote.fee, lang), all: money(quote.total + quote.fee, lang) })}
          {quote.first_free ? ` ${t('srw_first_free')}` : ''}
          {quote.total + quote.fee > quote.balance ? ` ${t('srw_quote_short', { balance: money(quote.balance, lang) })}` : ''}
        </p>
      )}
      <p className={styles.small}>{kind === 'cash' ? t('srw_cash_note') : t('srw_credit_note')}</p>
      {message && <p className={message.good ? styles.good : styles.problem} role="alert">{message.text}</p>}
      <button type="submit" className={styles.primary} disabled={busy}>{busy ? t('srw_funding') : t('srw_fund')}</button>
    </form>
  );
}
