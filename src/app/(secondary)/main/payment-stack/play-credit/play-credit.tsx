'use client';

import { useEffect, useRef, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePlayCredit, type PlayCredit as Credit } from '@/lib/stacks/play-credit-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { Coins, PictureCard, coinsText } from '../pay-flow/pay-card';
import { creditFrom, firstToGo, timeLeft, type CreditKind } from './credit-words';
import { useVoucher } from './use-voucher';
import styles from './play-credit.module.css';

// Solid, one for each way credit is earned.
const PATH: Record<CreditKind, string> = {
  level: 'M12 17.27 18.18 21l-1.64-7.03L22 9.24l-7.19-.61L12 2 9.19 8.63 2 9.24l5.46 4.73L5.82 21z',
  first: 'M8 5v14l11-7z',
  report: 'M14.4 6 14 4H5v17h2v-7h5.6l.4 2h7V6z',
  invite: 'M15 12c2.21 0 4-1.79 4-4s-1.79-4-4-4-4 1.79-4 4 1.79 4 4 4zm-9-2V7H4v3H1v2h3v3h2v-3h3v-2H6zm9 4c-2.67 0-8 1.34-8 4v2h16v-2c0-2.66-5.33-4-8-4z',
  change: 'M12 4V1L8 5l4 4V6c3.31 0 6 2.69 6 6 0 1.01-.25 1.97-.7 2.8l1.46 1.46A7.93 7.93 0 0 0 20 12c0-4.42-3.58-8-8-8zm0 14c-3.31 0-6-2.69-6-6 0-1.01.25-1.97.7-2.8L5.24 7.74A7.93 7.93 0 0 0 4 12c0 4.42 3.58 8 8 8v3l4-4-4-4v3z',
  gift: 'M20 6h-2.18c.11-.31.18-.65.18-1a3 3 0 0 0-5.5-1.65l-.5.67-.5-.68A3 3 0 0 0 6 5c0 .35.07.69.18 1H4c-1.1 0-2 .9-2 2v3h20V8c0-1.1-.9-2-2-2zM9 6a1 1 0 1 1 0-2 1 1 0 0 1 0 2zm6 0a1 1 0 1 1 0-2 1 1 0 0 1 0 2zM3 13v6c0 1.1.9 2 2 2h6v-8H3zm10 0v8h6c1.1 0 2-.9 2-2v-6h-8z',
  group: 'M16 11c1.66 0 2.99-1.34 2.99-3S17.66 5 16 5s-3 1.34-3 3 1.34 3 3 3zm-8 0c1.66 0 2.99-1.34 2.99-3S9.66 5 8 5 5 6.34 5 8s1.34 3 3 3zm0 2c-2.33 0-7 1.17-7 3.5V19h14v-2.5c0-2.33-4.67-3.5-7-3.5zm8 0c-.29 0-.62.02-.97.05 1.16.84 1.97 1.97 1.97 3.45V19h6v-2.5c0-2.33-4.67-3.5-7-3.5z',
  advert: 'M12 4.5C7 4.5 2.73 7.61 1 12c1.73 4.39 6 7.5 11 7.5s9.27-3.11 11-7.5c-1.73-4.39-6-7.5-11-7.5zM12 17a5 5 0 1 1 0-10 5 5 0 0 1 0 10zm0-8a3 3 0 1 0 0 6 3 3 0 0 0 0-6z',
  hunt: 'M12 2C8.13 2 5 5.13 5 9c0 5.25 7 13 7 13s7-7.75 7-13c0-3.87-3.13-7-7-7zm0 9.5a2.5 2.5 0 0 1 0-5 2.5 2.5 0 0 1 0 5z',
  label: 'M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z',
  reward: 'M19 5h-2V3H7v2H5c-1.1 0-2 .9-2 2v1c0 2.55 1.92 4.63 4.39 4.94.63 1.5 1.98 2.63 3.61 2.96V19H7v2h10v-2h-4v-3.1c1.63-.33 2.98-1.46 3.61-2.96C19.08 12.63 21 10.55 21 8V7c0-1.1-.9-2-2-2zM5 8V7h2v3.82C5.84 10.4 5 9.3 5 8zm14 0c0 1.3-.84 2.4-2 2.82V7h2v1z',
};

/**
 * Play credit (owner, 27 Dec 2026): what it is worth and what goes first, whether entries use it, one box for any code, then where each
 * came from. Used and expired ones stand behind a switch, never as a second list. `joining`: opened from an entry, so Back is the way on.
 */
export default function PlayCredit({ joining = false }: { joining?: boolean }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav(), toast = useToast();
  nav.title(t('pcr_title'));
  const { summary, failed, load, reload, setSummary } = usePlayCredit(lang);
  const late = useWaitedTooLong(!summary, failed), voucher = useVoucher(), saving = useRef(false);
  const [picked, setPicked] = useState<'ready' | 'past' | null>(null);
  const me = userData?.usersId;
  useEffect(() => { if (me) load(); }, [me, load]);
  usePageLifecycle(nav, { onResume: () => { if (me) reload(); } }, [me, reload]);

  const day = (iso: string) => new Date(iso).toLocaleDateString(lang, { day: 'numeric', month: 'short', ...(new Date(iso).getFullYear() === new Date().getFullYear() ? {} : { year: 'numeric' }) });
  const flip = async () => {
    if (!summary || saving.current) return;
    const on = !summary.autoUse;
    saving.current = true;
    setSummary((s) => (s ? { ...s, autoUse: on } : s));
    const { data, error } = await supabaseBrowser.rpc('play_credit_set_auto', { p_on: on });
    saving.current = false;
    if (!error && data?.status === 'Credit.saved') return;
    setSummary((s) => (s ? { ...s, autoUse: !on } : s));
    toast.show({ id: 'credit-auto', tone: 'error', message: t('pcr_auto_failed') });
  };

  const row = (c: Credit) => {
    const from = creditFrom(c), left = timeLeft(c.expires), past = !!c.state;
    const when = c.state === 'used' ? t('pcr_used') : c.state ? t('pcr_expired', { date: c.expires ? day(c.expires) : '' })
      : left.say === 'none' ? t('pcr_no_expiry') : left.say === 'date' ? t('pcr_expires', { date: day(c.expires!) }) : t(`gift_left_${left.say === 'days' ? 'day' : 'hour'}${left.n === 1 ? '' : 's'}`, { n: left.n });
    return (
      <li key={c.id} className={styles.row} data-past={past}>
        <span className={styles.icon} aria-hidden="true"><svg viewBox="0 0 24 24" fill="currentColor"><path d={PATH[from.kind]} /></svg></span>
        <span className={styles.words}><b>{from.name ?? t(`pcr_src_${from.kind}`)}</b><span data-soon={!past && 'soon' in left && left.soon}>{when}</span></span>
        <span className={styles.end}><b><CurrencySymbol size={15} />{coinsText(past ? c.amount : c.remaining, lang)}</b>{!past && c.remaining < c.amount && <span>{t('pcr_of', { amount: coinsText(c.amount, lang) })}</span>}</span>
      </li>
    );
  };

  const bar = <Header title={t('pcr_title')} theme={theme} onBack={() => nav.pop()} position="static" />;
  if (!summary) {
    return (
      <Scaffold appBar={bar}>
        <div className={styles.page}>
          {failed || late ? <p className={styles.failed} role="alert">{t(failed ? 'cf_load_failed' : 'taking_long')}<button type="button" onClick={reload}>{t('try_again')}</button></p>
            : <><div className={styles.wait} role="status" aria-label={t('loading')} /><div className={styles.waitRow} /><div className={styles.waitRow} /></>}
        </div>
      </Scaffold>
    );
  }

  const { credits, history, balance, autoUse } = summary, first = firstToGo(credits);
  const which = picked ?? (credits.length || !history.length ? 'ready' : 'past'), list = which === 'ready' ? credits : history, nothing = !credits.length && !history.length;
  return (
    <Scaffold appBar={bar}>
      <div className={styles.page}>
        <div className={styles.lead}>
          <PictureCard live>
            <div className={styles.face}>
              <b className={styles.coins}><Coins n={balance} size={42} /></b>
              <span>{t('pcr_only')}</span>
              {first && <em>{t('pcr_use_by', { amount: coinsText(first.amount, lang), date: day(first.at) })}</em>}
            </div>
            <label className={styles.auto}>
              <span><b>{t('pcr_first')}</b><small>{t(autoUse ? 'pcr_first_on' : 'pcr_first_off')}</small></span>
              <input type="checkbox" role="switch" className={styles.switch} checked={autoUse} onChange={() => void flip()} />
            </label>
          </PictureCard>

          <form className={styles.code} onSubmit={(e) => { e.preventDefault(); void voucher.add(); }}>
            <TextInput id="credit-code" name="credit-code" label={voucher.locked ? t('pcr_code_password', { code: voucher.code! }) : t('pcr_code')} hint={voucher.locked ? undefined : t('pcr_code_hint')}
              value={voucher.text} onChange={voucher.type} maxLength={60} autoComplete="off" classNames={authFieldClasses(voucher.said && !voucher.said.good ? 'error' : 'default')}
              suffix={<button type="submit" className={styles.add} disabled={voucher.busy || !voucher.text.trim()}>{voucher.busy ? <i className={styles.spinner} role="status" aria-label={t('pcr_adding')} /> : t('pcr_add')}</button>} />
            {voucher.said && <p className={styles.said} data-good={voucher.said.good} role={voucher.said.good ? 'status' : 'alert'}>{voucher.said.text}</p>}
            {voucher.said?.phone && <button type="button" className={styles.quiet} onClick={() => void nav.goToGroupId('profile-stack').then((p) => p.push('edit_profile'))}>{t('pcr_add_phone')}</button>}
            {voucher.locked && <button type="button" className={styles.quiet} onClick={voucher.another}>{t('pcr_code_other')}</button>}
          </form>
        </div>

        <section className={styles.list} aria-label={t('pcr_ready')}>
          {nothing ? (
            <div className={styles.none}><h2>{t('pcr_none')}</h2><p>{t('pcr_none_note')}</p></div>
          ) : <>
            {history.length > 0 && (
              <div className={styles.which} role="tablist" aria-label={t('pcr_title')}>
                {(['ready', 'past'] as const).map((v) => <button key={v} type="button" role="tab" aria-selected={which === v} onClick={() => setPicked(v)}>{t(`pcr_${v}`)}</button>)}
              </div>
            )}
            {list.length ? <ul>{list.map(row)}</ul> : <p className={styles.empty}>{t('pcr_none_ready')}</p>}
          </>}
        </section>
      </div>
      {!joining && <><FloatingActionSpacer /><FloatingAction align="center" wide label={t(balance > 0 ? 'pcr_play' : 'tn_invite')} onClick={() => void (balance > 0 ? nav.goToGroupId('quiz-stack') : nav.goToGroupId('rewards-stack', { section: 'friends' }))} /></>}
    </Scaffold>
  );
}
