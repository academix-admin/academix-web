'use client';

import { useState } from 'react';
import { Scaffold, useNav, useLocation, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useOpen } from '@/lib/stacks/open-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useAdDashboard, naira, amount as coinAmount, type MyAdvert } from './use-ad-dashboard';
import styles from './ads.module.css';
import { moneyMoved } from '@/lib/stacks/effects';

/**
 * My adverts (_ads_01): the advert balance with Add (from the wallet; short? the top up opens in this stack) and Return
 * to wallet; the totals; every advert with its state (Checking, Live, Paused, Not approved and why) and results; the
 * record. Tap an advert to change it, pause it or run it again.
 */
export default function MyAdverts() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { add: canAdd } = useOpen();
  const location = useLocation();
  nav.title(t('ads_mine_title'));
  const { state, data, reload } = useAdDashboard();
  usePageLifecycle(nav, { onResume: reload }, [reload]);

  const [adding, setAdding] = useState(false);
  const [amount, setAmount] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(
    () => (location?.params?.sent ? { text: t(location.params.sent === 'yes' ? 'ads_sent' : 'ads_saved_not_funded'), good: location.params.sent === 'yes' } : null));

  const value = Number(amount) || 0;
  const wallet = data?.wallet ?? 0;
  const shortBy = Math.max(0, Math.ceil(value - wallet));
  const totals = (data?.adverts ?? []).reduce((s, a) => ({ views: s.views + Number(a.views), taps: s.taps + Number(a.taps), people: s.people + Number(a.people) }), { views: 0, taps: 0, people: 0 });

  const add = async () => {
    if (busy || value <= 0 || shortBy > 0) return;
    setBusy(true); setMessage(null);
    const { data: r } = await supabaseBrowser.rpc('ad_account_fund', { p_amount: value });
    setBusy(false);
    if (r?.status === 'Ads.funded') { setAmount(''); setAdding(false); setMessage({ text: t('ads_added'), good: true }); moneyMoved({ wallet: -value, adverts: value }); return; }
    setMessage({ text: t(r?.status === 'Ads.too_small' ? 'ads_too_small' : 'ads_fund_failed', { min: naira(data?.min_fund ?? 500, lang) }), good: false });
  };
  const giveBack = async () => {
    if (busy || !data || Number(data.account.balance) <= 0) return;
    setBusy(true); setMessage(null);
    const { data: r } = await supabaseBrowser.rpc('ad_account_return', { p_amount: null });
    setBusy(false);
    if (r?.status === 'Ads.returned') { setMessage({ text: t('ads_returned', { amount: naira(r.amount, lang) }), good: true }); moneyMoved({ wallet: Number(r.amount) || 0, adverts: -(Number(r.amount) || 0) }); return; }
    setMessage({ text: t('ads_return_failed'), good: false });
  };

  const pill = (a: MyAdvert) => {
    if (a.status === 'ended') return { cls: styles.pill, text: t('ads_state_ended') };
    if (a.review_status === 'rejected') return { cls: `${styles.pill} ${styles.pillWarn}`, text: t('ads_state_rejected') };
    if (a.review_status === 'waiting') return { cls: styles.pill, text: t('ads_state_checking') };
    if (a.status === 'paused') return { cls: styles.pill, text: t('ads_state_paused') };
    return { cls: `${styles.pill} ${styles.pillLive}`, text: t('ads_state_live') };
  };

  const some = (what: 'views' | 'taps' | 'people', n: number) => t(n === 1 ? `ads_${what}_one` : `ads_${what}_n`, { n: n.toLocaleString(lang) });
  return (
    <Scaffold appBar={<Header title={t('ads_mine_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'failed' && <p className={styles.problem}>{t('cf_load_failed')}</p>}
        {data && (
          <>
            <section className={styles.money} aria-label={t('ads_money')}>
              <p className={styles.moneyLine}>{t('ads_money')}</p>
              <p className={styles.moneyBig}><CurrencySymbol size={26} />{coinAmount(data.account.balance, lang)}</p>
              <p className={styles.moneyLine}>{t('ads_money_line', { wallet: naira(wallet, lang) })}</p>
              <div className={styles.headRow} style={{ marginTop: 8, justifyContent: 'flex-start', flexWrap: 'wrap' }}>
                <button type="button" className={styles.inline} onClick={() => { setAdding((v) => !v); setMessage(null); }}>{t('ads_add_money')}</button>
                <button type="button" className={styles.quietBtn} disabled={busy || Number(data.account.balance) <= 0} onClick={() => void giveBack()}>{t('ads_return')}</button>
              </div>
            </section>

            {adding && (
              <form className={styles.section} onSubmit={(e) => { e.preventDefault(); void add(); }}>
                <TextInput id="ads-add" name="ads-add" label={t('ads_fund_label')} hint={t('ads_fund_hint', { min: naira(data.min_fund, lang) })} value={amount}
                  onChange={(v) => setAmount(v.replace(/[^0-9.]/g, ''))} inputMode="decimal" maxLength={9} classNames={authFieldClasses('default')}
                  suffix={<button type="submit" className={styles.inline} disabled={busy || value <= 0 || shortBy > 0}>{busy ? t('ads_saving') : t('ads_add')}</button>} />
                {shortBy > 0 && (
                  <div className={styles.short}>
                    <p>{t('ads_short', { amount: naira(shortBy, lang) })}{!canAdd && ` ${t('ads_add_soon')}`}</p>
                    {canAdd && <button type="button" className={styles.inline} onMouseDown={(e) => e.preventDefault()} onClick={() => void nav.push('top_up_page', { amount: shortBy })}>{t('ads_top_up', { amount: naira(shortBy, lang) })}</button>}
                  </div>
                )}
              </form>
            )}
            {message && <p className={message.good ? styles.good : styles.problem} role="status">{message.text}</p>}

            <div className={styles.stats}>
              <div className={styles.stat}><b><CurrencySymbol size={17} />{coinAmount(data.account.spent_total, lang)}</b><span>{t('ads_stat_spent')}</span></div>
              <div className={styles.stat}><b>{totals.people.toLocaleString(lang)}</b><span>{t('ads_stat_people')}</span></div>
              <div className={styles.stat}><b>{totals.views.toLocaleString(lang)}</b><span>{t('ads_stat_views')}</span></div>
              <div className={styles.stat}><b>{totals.taps.toLocaleString(lang)}</b><span>{t('ads_stat_taps')}</span></div>
            </div>

            <section className={styles.section} aria-labelledby="ads-list">
              <div className={styles.headRow}>
                <h2 id="ads-list" className={styles.h2}>{t('ads_list')}</h2>
                {data.adverts.length > 0 && <button type="button" className={styles.inline} onClick={() => void nav.push('advertise_page', {})}>{t('ads_new')}</button>}
              </div>
              {data.adverts.length === 0 ? (
                <div className={styles.empty}><p>{t('ads_none')}</p>
                  <button type="button" className={styles.inline} onClick={() => void nav.push('advertise_page', {})}>{t('ads_first')}</button></div>
              ) : (
                <ul className={styles.list}>
                  {data.adverts.map((a) => {
                    const p = pill(a);
                    return (
                      <li key={a.campaign_id}>
                        <button type="button" className={styles.row} onClick={() => void nav.push('advert_detail', { id: a.campaign_id })}>
                          <span className={styles.rowWords}>
                            <span className={styles.rowTitle}>{a.title}</span>
                            <span className={styles.rowMeta}>
                              {a.review_status === 'rejected' && a.review_note ? a.review_note
                                : [naira(a.spent, lang), some('views', a.views), some('taps', a.taps), some('people', a.people)].join(' · ')}
                            </span>
                          </span>
                          <span className={p.cls}>{p.text}</span>
                        </button>
                      </li>
                    );
                  })}
                </ul>
              )}
            </section>

            {data.record.length > 0 && (
              <section className={styles.section} aria-labelledby="ads-record">
                <h2 id="ads-record" className={styles.h2}>{t('ads_record')}</h2>
                <ul className={styles.list}>
                  {data.record.slice(0, 12).map((r, i) => (
                    <li key={i} className={styles.row} style={{ cursor: 'default' }}>
                      <span className={styles.rowWords}>
                        <span className={styles.rowTitle}>{t(`ads_rec_${r.kind}`)}</span>
                        <span className={styles.rowMeta}>{new Date(r.created_at).toLocaleString(lang, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}</span>
                      </span>
                      <span className={styles.rowMeta}>{r.kind === 'fund' ? '+' : '−'}{naira(r.amount, lang)}</span>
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
