'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { naira } from './use-ad-dashboard';
import styles from './ads.module.css';
import { giftEnded, giftMade, keepHeld } from '@/lib/stacks/effects';

/**
 * Gift codes (_gift_01; owner 24 Dec 2026: every player can sponsor one): make one from the wallet (coins each, how many
 * people, optional code, message, how long, age, my country) and see yours with what was claimed; End returns the rest at
 * once. Short on coins? Top up opens in this stack with the amount needed (pay in place).
 */

type Gift = { gift_id: string; code: string; message: string | null; unit: number; max_claims: number; claims: number; min_age: number;
  my_country: boolean; expires_at: string; status: 'live' | 'ended'; returned: number; created_at: string };
type Loaded = { wallet: number; min_unit: number; max_claims: number; gifts: Gift[] } | 'failed' | null;
const KEY = 'gift-codes';
const keepFocus = (e: React.MouseEvent) => e.preventDefault();

export default function GiftCodes() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('gift_title'));
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow' });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('gift_mine');
      if (error || data?.status !== 'Gift.ok') { set(keepHeld(get())); return; }
      set({ wallet: Number(data.wallet ?? 0), min_unit: Number(data.min_unit ?? 50), max_claims: Number(data.max_claims ?? 1000), gifts: (data.gifts ?? []) as Gift[] });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: reload }, [reload]);

  const [unit, setUnit] = useState('');
  const [claims, setClaims] = useState('');
  const [code, setCode] = useState('');
  const [message, setMessage] = useState('');
  const [days, setDays] = useState<number>(7);
  const [minAge, setMinAge] = useState<number>(0);
  const [myCountry, setMyCountry] = useState(false);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<{ text: string; good: boolean; code?: string } | null>(null);
  const [copied, setCopied] = useState(false);

  const data = state && typeof state === 'object' ? state : null;
  const u = Number(unit) || 0; const n = Number(claims) || 0;
  const total = u * n;
  const shortBy = data ? Math.max(0, Math.ceil(total - data.wallet)) : 0;
  const ready = !!data && u >= data.min_unit && n >= 1 && n <= data.max_claims && shortBy === 0 && !busy;

  const create = async () => {
    if (!ready) return;
    setBusy(true); setResult(null); setCopied(false);
    const { data: r } = await supabaseBrowser.rpc('gift_create', { p: { unit: u, claims: n, code: code.trim() || null, message: message.trim() || null, days, min_age: minAge, my_country: myCountry } });
    setBusy(false);
    if (r?.status === 'Gift.created') {
      setResult({ text: t('gift_created', { code: r.code, unit: naira(u, lang) }), good: true, code: r.code });
      giftMade({ gift_id: String(r.gift_id), code: r.code, message: message.trim() || null, unit: u, max_claims: n, min_age: minAge, my_country: myCountry, days, total: Number(r.total) || total });
      setUnit(''); setClaims(''); setCode(''); setMessage('');
      return;
    }
    const key = String(r?.status ?? '').replace('Gift.', 'gift_');
    setResult({ text: t(['gift_unit_too_small', 'gift_bad_claims', 'gift_bad_code', 'gift_code_taken'].includes(key) ? key : 'gift_failed',
      { min: naira(data?.min_unit ?? 50, lang), max: String(data?.max_claims ?? 1000) }), good: false });
  };
  const end = async (g: Gift) => {
    if (busy) return;
    setBusy(true);
    const { data: r } = await supabaseBrowser.rpc('gift_end', { p_gift: g.gift_id });
    setBusy(false);
    setResult(r?.status === 'Gift.ended_by_you' ? { text: t('gift_ended_msg', { amount: naira(r.returned, lang) }), good: true } : { text: t('gift_failed'), good: false });
    if (r?.status === 'Gift.ended_by_you') giftEnded(g.gift_id, Number(r.returned) || 0); else reload();
  };
  const copy = async (c: string) => {
    try { await navigator.clipboard.writeText(c); setCopied(true); } catch { setCopied(false); }
  };

  const chip = { root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };

  return (
    <Scaffold appBar={<Header title={t('gift_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page} style={{ maxWidth: 760 }}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'failed' && <p className={styles.problem}>{t('cf_load_failed')}</p>}
        {data && (
          <>
            <section className={styles.section} aria-labelledby="gift-new">
              <h2 id="gift-new" className={styles.h2}>{t('gift_new_title')}</h2>
              <p className={styles.sub}>{t('gift_lead')}</p>
              <TextInput id="gift-unit" name="gift-unit" label={t('gift_unit')} hint={t('gift_unit_hint', { min: naira(data.min_unit, lang) })} value={unit}
                onChange={(v) => setUnit(v.replace(/[^0-9]/g, ''))} inputMode="numeric" maxLength={7} classNames={authFieldClasses(unit && u < data.min_unit ? 'error' : 'default')} />
              <TextInput id="gift-claims" name="gift-claims" label={t('gift_claims')} hint={t('gift_claims_hint', { max: String(data.max_claims) })} value={claims}
                onChange={(v) => setClaims(v.replace(/[^0-9]/g, ''))} inputMode="numeric" maxLength={4} classNames={authFieldClasses('default')} />
              <TextInput id="gift-code" name="gift-code" label={t('gift_code')} hint={t('gift_code_hint')} value={code}
                onChange={(v) => setCode(v.toUpperCase().replace(/[^A-Z0-9]/g, ''))} maxLength={20} classNames={authFieldClasses('default')} />
              <TextInput id="gift-message" name="gift-message" label={t('gift_message')} hint={t('gift_message_hint')} value={message} onChange={setMessage} maxLength={140} classNames={authFieldClasses('default')} />
              <ChoiceChips<number> label={t('gift_days')} options={[1, 7, 30].map((d) => ({ value: d, label: t(`gift_d${d}`) }))} value={days} onChange={setDays} classNames={chip} />
              <ChoiceChips<number> label={t('gift_age')} options={[0, 13, 16, 18].map((a) => ({ value: a, label: a === 0 ? t('ads_age_all') : `${a}+` }))} value={minAge} onChange={setMinAge} classNames={chip} />
              <label className={styles.switchRow}>
                <span className={styles.switchWords}><b>{t('gift_my_country')}</b></span>
                <input type="checkbox" role="switch" className={styles.switch} checked={myCountry} onChange={(e) => setMyCountry(e.target.checked)} />
              </label>
              <div className={styles.money}>
                <p className={styles.moneyBig}><CurrencySymbol size={26} /> {Math.round(total).toLocaleString(lang)}</p>
                <p className={styles.moneyLine}>{t('gift_wallet', { wallet: naira(data.wallet, lang) })}</p>
              </div>
              {shortBy > 0 && (
                <div className={styles.short}>
                  <p>{t('gift_short', { amount: naira(shortBy, lang) })}</p>
                  <button type="button" className={styles.inline} onMouseDown={keepFocus} onClick={() => void nav.push('top_up_page', { amount: shortBy })}>{t('ads_top_up', { amount: naira(shortBy, lang) })}</button>
                </div>
              )}
              {result && (
                <div className={result.good ? styles.good : styles.problem} role="status" style={{ display: 'grid', gap: 8 }}>
                  <span>{result.text}</span>
                  {result.code && <button type="button" className={styles.quietBtn} style={{ justifySelf: 'start' }} onClick={() => void copy(result.code!)}>{copied ? t('gift_copied') : t('gift_copy')}</button>}
                </div>
              )}
              <button type="button" className={styles.primary} disabled={!ready} onMouseDown={keepFocus} onClick={() => void create()}>{busy ? t('gift_creating') : t('gift_create')}</button>
            </section>

            <section className={styles.section} aria-labelledby="gift-mine">
              <h2 id="gift-mine" className={styles.h2}>{t('gift_mine')}</h2>
              {data.gifts.length === 0 ? <div className={styles.empty}><p>{t('gift_none')}</p></div> : (
                <ul className={styles.list}>
                  {data.gifts.map((g) => (
                    <li key={g.gift_id} className={styles.row} style={{ cursor: 'default', flexWrap: 'wrap' }}>
                      <span className={styles.rowWords}>
                        <span className={styles.rowTitle}>{g.code}</span>
                        <span className={styles.rowMeta}>{t('gift_row', { claims: String(g.claims), max: String(g.max_claims), unit: naira(g.unit, lang) })}{g.message ? ` · ${g.message}` : ''}</span>
                      </span>
                      <span className={`${styles.pill} ${g.status === 'live' ? styles.pillLive : ''}`}>{t(g.status === 'live' ? 'gift_live' : 'gift_ended')}</span>
                      {g.status === 'live' && (
                        <span style={{ display: 'flex', gap: 8, width: '100%' }}>
                          <button type="button" className={styles.quietBtn} onClick={() => void copy(g.code)}>{t('gift_copy')}</button>
                          <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => void end(g)}>{t('gift_end')}</button>
                        </span>
                      )}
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
