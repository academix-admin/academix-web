'use client';

import { useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { usePlayCredit, creditSource, type PlayCredit as Credit } from '@/lib/stacks/play-credit-stack';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import styles from './play-credit.module.css';
import { moneyMoved, rewardClaimed } from '@/lib/stacks/effects';

/**
 * Play credit (ACADEMIX_PLAN 5.4i, owner 23 Dec 2026): what makes up your play credit, like a second
 * account. The total; "Use play credit for entries" (on unless you turn it off: entries take play credit
 * first, soonest expiry first, then your balance); a voucher box (a code typed once adds to it); each
 * live credit with where it came from, what is left and when it expires; then the used and expired
 * ones. Play credit pays entries only; it cannot be withdrawn.
 */

const money = (n: number, lang: string) => new Intl.NumberFormat(lang, { maximumFractionDigits: 0 }).format(n);

export default function PlayCredit() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('pcr_title'));
  const { summary, load, reload, setSummary } = usePlayCredit(lang);
  const [saving, setSaving] = useState(false);
  const [voucher, setVoucher] = useState('');
  const [password, setPassword] = useState('');
  const [needPassword, setNeedPassword] = useState(false);
  const [claiming, setClaiming] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(null);

  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const toggle = async () => {
    if (!summary || saving) return;
    const next = !summary.autoUse;
    setSaving(true);
    setSummary((s) => (s ? { ...s, autoUse: next } : s));
    const { data, error } = await supabaseBrowser.rpc('play_credit_set_auto', { p_on: next });
    setSaving(false);
    if (error || data?.status !== 'Credit.saved') setSummary((s) => (s ? { ...s, autoUse: !next } : s));
  };

  const claim = async () => {
    const code = voucher.trim();
    setMessage(null);
    if (!code || claiming) return;
    setClaiming(true);
    // _gift_01: a player's gift code first; not one of those, then the older giveback codes
    const gift = await supabaseBrowser.rpc('gift_claim', { p_code: code });
    const gs = String(gift.data?.status ?? '');
    if (!gift.error && gs && gs !== 'Gift.not_found') {
      setClaiming(false);
      if (gs === 'Gift.claimed') {
        setVoucher(''); setMessage({ text: t('pcr_voucher_gift_claimed', { amount: String(gift.data.amount), from: String(gift.data.from ?? '') }), good: true });
        moneyMoved({ credit: Number(gift.data.amount) || 0 }); return;
      }
      setMessage({ text: t(`pcr_voucher_gift_${gs.replace('Gift.', '')}`), good: false });
      return;
    }
    const { data, error } = await supabaseBrowser.rpc('claim_giveback_code', { p_giveback_code: code, p_locale: lang, ...(password ? { p_password: password } : {}) });
    setClaiming(false);
    const s = error ? 'error' : String(data?.status ?? 'error');
    if (s === 'Giveback.claimed') {
      setVoucher(''); setPassword(''); setNeedPassword(false);
      setMessage({ text: t('pcr_voucher_added'), good: true });
      rewardClaimed();
      return;
    }
    if (s === 'Giveback.invalid_password' && !needPassword) { setNeedPassword(true); setMessage({ text: t('pcr_voucher_password'), good: false }); return; }
    setMessage({ text: t(`pcr_voucher_${s.replace('Giveback.', '')}`), good: false });
  };

  const expiry = (c: Credit) => c.expires
    ? new Date(c.expires).toLocaleDateString(lang, { day: 'numeric', month: 'short', year: 'numeric' })
    : null;

  return (
    <Scaffold appBar={<Header title={t('pcr_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {!summary ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : (
          <>
            <section className={styles.total} aria-labelledby="pcr-total">
              <span id="pcr-total" className={styles.totalLabel}>{t('pcr_total')}</span>
              <span className={styles.totalAmount}><CurrencySymbol size={22} /> {money(summary.balance, lang)}</span>
              <span className={styles.totalNote}>{t('pcr_lead')}</span>
            </section>

            <label className={styles.switchRow}>
              <span className={styles.switchWords}>
                <span className={styles.switchTitle}>{t('pcr_auto')}</span>
                <span className={styles.switchBody}>{summary.autoUse ? t('pcr_auto_on') : t('pcr_auto_off')}</span>
              </span>
              <input type="checkbox" role="switch" className={styles.switch} checked={summary.autoUse} disabled={saving} onChange={() => void toggle()} />
            </label>

            <form className={styles.voucher} onSubmit={(e) => { e.preventDefault(); void claim(); }}>
              <TextInput id="pcr-voucher" name="pcr-voucher" label={t('pcr_voucher')} hint={t('pcr_voucher_hint')} value={voucher}
                onChange={(v) => setVoucher(v.toUpperCase())} maxLength={40} classNames={authFieldClasses('default')}
                suffix={<button type="submit" className={styles.inlineAdd} disabled={claiming || !voucher.trim()}>{claiming ? t('pcr_adding') : t('pcr_add')}</button>} />
              {needPassword && (
                <TextInput id="pcr-voucher-password" name="pcr-voucher-password" label={t('pcr_voucher_password_label')} value={password}
                  onChange={setPassword} maxLength={60} classNames={authFieldClasses('default')} />
              )}
              {message && <p className={message.good ? styles.good : styles.problem} role="status">{message.text}</p>}
            </form>

            <section className={styles.section} aria-labelledby="pcr-live">
              <h2 id="pcr-live" className={styles.h2}>{t('pcr_live')}</h2>
              {summary.credits.length === 0 ? (
                <p className={styles.empty}>{t('pcr_none')}</p>
              ) : (
                <ul className={styles.list}>
                  {summary.credits.map((c) => (
                    <li key={c.id} className={styles.row}>
                      <span className={styles.words}>
                        <span className={styles.source}>{creditSource(c, t)}</span>
                        <span className={styles.meta}>
                          {expiry(c) ? t('pcr_expires', { date: expiry(c)! }) : t('pcr_no_expiry')}
                          {c.remaining < c.amount ? ` · ${t('pcr_of', { amount: money(c.amount, lang) })}` : ''}
                        </span>
                      </span>
                      <span className={styles.amount}><CurrencySymbol size={13} /> {money(c.remaining, lang)}</span>
                    </li>
                  ))}
                </ul>
              )}
            </section>

            {summary.history.length > 0 && (
              <section className={styles.section} aria-labelledby="pcr-history">
                <h2 id="pcr-history" className={styles.h2}>{t('pcr_history')}</h2>
                <ul className={styles.list}>
                  {summary.history.map((c) => (
                    <li key={c.id} className={`${styles.row} ${styles.rowPast}`}>
                      <span className={styles.words}>
                        <span className={styles.source}>{creditSource(c, t)}</span>
                        <span className={styles.meta}>
                          {c.state === 'used' ? t('pcr_used') : t('pcr_expired', { date: expiry(c) ?? '' })}
                        </span>
                      </span>
                      <span className={styles.amountPast}><CurrencySymbol size={13} /> {money(c.amount, lang)}</span>
                    </li>
                  ))}
                </ul>
              </section>
            )}
          </>
        )}
      </div>
    </Scaffold>
  );
}
