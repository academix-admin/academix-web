'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from '../question-bank/question-bank.module.css';
import own from './money-rewards.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * Money and rewards (ACADEMIX_PLAN 5.4m, _treasury_03; owner 24 Dec 2026), for administrators (treasury_overview checks
 * the role). Every naira Academix keeps is split into envelopes by the income map; the rewards envelope fills the play
 * credit pots. Here: each envelope's balance with a box to record a payment out (with its note), each pot with a box to
 * add money, an advert payment box, and the latest movements.
 */

type Envelope = { envelope: string; balance: number; received: number; spent: number };
type Pot = { pot: string; balance: number; funded: number; given: number };
type Move = { created_at: string; kind: string; envelope?: string; pot?: string; source?: string; amount: number; note?: string };
type Overview = { envelopes: Envelope[]; pots: Pot[]; map: Record<string, number>; income: Move[]; credit: Move[] };
type Loaded = Overview | 'denied' | 'failed' | null;
const KEY = 'money-rewards-overview';
const ENVELOPES = ['rewards', 'salaries', 'servers', 'operations', 'tax', 'reserve', 'ceo', 'growth'];
const POTS = ['streak', 'mission', 'achievement', 'level', 'invite', 'report', 'promo', 'advert', 'hunt'];

function useMoneyOverview() {
  const { userData } = useUserData();
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow' });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('treasury_overview', { p_days: 30 });
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Treasury.not_allowed') { set('denied'); return; }
      set({
        envelopes: (data?.envelopes ?? []) as Envelope[], pots: (data?.pots ?? []) as Pot[],
        map: (data?.income_map ?? {}) as Record<string, number>,
        income: (data?.income_recent ?? []) as Move[], credit: (data?.recent ?? []) as Move[],
      });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  return { state, reload };
}

export default function MoneyRewards() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('mr_title'));
  const { state, reload } = useMoneyOverview();
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const [open, setOpen] = useState<string | null>(null);
  const [amount, setAmount] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(null);

  const data = state && typeof state === 'object' ? state : null;
  const money = (v: number) => `${Math.round(Number(v) || 0).toLocaleString(lang)} ${lang.startsWith('fr') ? 'pièces' : 'coins'}`;   // amounts are coins
  const env = (k: string) => data?.envelopes.find((e) => e.envelope === k) ?? { envelope: k, balance: 0, received: 0, spent: 0 };
  const pot = (k: string) => data?.pots.find((p) => p.pot === k) ?? { pot: k, balance: 0, funded: 0, given: 0 };
  const kept = data ? data.envelopes.reduce((s, e) => s + Number(e.received || 0), 0) : 0;
  const potsTotal = data ? data.pots.reduce((s, p) => s + Number(p.balance || 0), 0) : 0;
  const value = Number(amount.replace(/[^0-9.]/g, ''));

  const toggle = (id: string) => { setOpen((o) => (o === id ? null : id)); setAmount(''); setNote(''); setMessage(null); };

  const submit = async (id: string) => {
    if (busy || !(value > 0)) return;
    const [kind, key] = id.split(':');
    if (kind === 'env' && !note.trim()) { setMessage({ text: t('mr_note_needed'), good: false }); return; }
    setBusy(true); setMessage(null);
    const call = kind === 'env'
      ? supabaseBrowser.rpc('income_spend', { p_envelope: key, p_amount: value, p_note: note.trim() })
      : kind === 'advert'
        ? supabaseBrowser.rpc('treasury_fund', { p_amount: value, p_source: 'advert', p_note: note.trim() || null })
        : supabaseBrowser.rpc('treasury_fund', { p_amount: value, p_source: 'owner', p_note: note.trim() || null, p_pot: key });
    const { data: res, error } = await call;
    setBusy(false);
    const ok = !error && (res?.status === 'Income.ok' || res?.status === 'Treasury.ok');
    if (!ok) { setMessage({ text: t('mr_failed'), good: false }); return; }
    setMessage({ text: kind === 'env' ? t('mr_recorded') : t('mr_added'), good: true });
    setAmount(''); setNote('');
    reload();
  };

  const form = (id: string, action: string, noteLabel: string) => (
    <form className={own.form} onSubmit={(e) => { e.preventDefault(); void submit(id); }}>
      <TextInput id={`mr-amount-${id}`} name="mr-amount" label={t('mr_amount')} value={amount} inputMode="decimal"
        onChange={(v) => setAmount(v.replace(/[^0-9.]/g, ''))} maxLength={12} classNames={authFieldClasses('default')} />
      <TextInput id={`mr-note-${id}`} name="mr-note" label={noteLabel} value={note} onChange={setNote} maxLength={120}
        classNames={authFieldClasses('default')}
        suffix={<button type="submit" className={own.inlineAction} disabled={busy || !(value > 0)}>{busy ? t('mr_saving') : action}</button>} />
      {message && <p className={message.good ? own.good : own.problem} role="status">{message.text}</p>}
    </form>
  );

  const moves = data ? [
    ...data.income.map((m) => ({ ...m, label: t(`mr_env_${m.envelope}`) })),
    ...data.credit.filter((m) => m.kind === 'fund' && (m.source === 'advert' || m.source === 'owner' || m.source === 'sponsor'))
      .map((m) => ({ ...m, label: t(`mr_pot_${m.pot ?? 'promo'}`) })),
  ].sort((a, b) => (a.created_at < b.created_at ? 1 : -1)).slice(0, 20) : [];

  return (
    <Scaffold appBar={<Header title={t('mr_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {state === 'failed' && (
          <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
        )}

        {data && (
          <>
            <section className={styles.hero} aria-label={t('mr_kept')}>
              <p className={styles.big}>{money(kept)}</p>
              <div className={styles.heroWords}>
                <p className={styles.heroLabel}>{t('mr_kept')}</p>
                <p className={styles.sub}>{t('mr_kept_sub', { pots: money(potsTotal) })}</p>
              </div>
            </section>

            <section className={styles.group} aria-labelledby="mr-env">
              <h2 id="mr-env" className={styles.h2}>{t('mr_envelopes')}</h2>
              <p className={styles.sub}>{t('mr_envelopes_sub')}</p>
              <ul className={styles.list}>
                {ENVELOPES.map((k) => {
                  const e = env(k); const id = `env:${k}`; const share = Math.round((data.map[k] ?? 0) * 100);
                  return (
                    <li key={k}>
                      <button type="button" className={styles.row} aria-expanded={open === id} disabled={k === 'rewards'}
                        onClick={() => k !== 'rewards' && toggle(id)}>
                        <span className={styles.who}>
                          <span className={styles.name}>{t(`mr_env_${k}`)}</span>
                          <span className={styles.sub}>{k === 'rewards' ? t('mr_rewards_note', { share: String(share) }) : t('mr_env_line', { share: String(share), in: money(e.received), out: money(e.spent) })}</span>
                        </span>
                        <span className={own.amount}>{money(e.balance)}</span>
                      </button>
                      {open === id && form(id, t('mr_record'), t('mr_note_spend'))}
                    </li>
                  );
                })}
              </ul>
            </section>

            <section className={styles.group} aria-labelledby="mr-pots">
              <h2 id="mr-pots" className={styles.h2}>{t('mr_pots')}</h2>
              <p className={styles.sub}>{t('mr_pots_sub')}</p>
              <ul className={styles.list}>
                {POTS.map((k) => {
                  const p = pot(k); const id = `pot:${k}`;
                  return (
                    <li key={k}>
                      <button type="button" className={styles.row} aria-expanded={open === id} onClick={() => toggle(id)}>
                        <span className={styles.who}>
                          <span className={styles.name}>{t(`mr_pot_${k}`)}</span>
                          <span className={styles.sub}>{t('mr_pot_line', { in: money(p.funded), given: money(p.given) })}</span>
                        </span>
                        <span className={Number(p.balance) > 0 ? own.amount : own.amountEmpty}>{money(p.balance)}</span>
                      </button>
                      {open === id && form(id, t('mr_add'), t('mr_note_optional'))}
                    </li>
                  );
                })}
                <li>
                  <button type="button" className={styles.row} aria-expanded={open === 'advert:'} onClick={() => toggle('advert:')}>
                    <span className={styles.who}>
                      <span className={styles.name}>{t('mr_advert_in')}</span>
                      <span className={styles.sub}>{t('mr_advert_sub')}</span>
                    </span>
                  </button>
                  {open === 'advert:' && form('advert:', t('mr_add'), t('mr_note_campaign'))}
                </li>
              </ul>
            </section>

            <section className={styles.group} aria-labelledby="mr-moves">
              <h2 id="mr-moves" className={styles.h2}>{t('mr_moves')}</h2>
              {moves.length === 0 ? <p className={styles.sub}>{t('mr_moves_none')}</p> : (
                <ul className={styles.list}>
                  {moves.map((m, i) => (
                    <li key={i} className={own.move}>
                      <span className={styles.who}>
                        <span className={styles.name}>{m.label}</span>
                        <span className={styles.sub}>
                          {new Date(m.created_at).toLocaleString(lang, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}
                          {m.note ? ` · ${m.note}` : ''}
                        </span>
                      </span>
                      <span className={m.kind === 'spend' ? own.out : own.amount}>{m.kind === 'spend' ? '−' : '+'}{money(m.amount)}</span>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          </>
        )}
      </div>
    </Scaffold>
  );
}
