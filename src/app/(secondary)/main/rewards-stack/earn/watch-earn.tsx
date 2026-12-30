'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './earn.module.css';
import { moneyMoved } from '@/lib/stacks/effects';

/**
 * Watch and earn (_earn_01): one rewarded advert at a time. It plays for its full length (the bar), then Collect asks
 * the server, which checks the time itself and pays play credit from the advert pot. Visit opens the advertiser's link.
 */

type Ad = { view_id: string; advertiser: string; title: string; body: string | null; image_url: string | null; link_url: string | null;
  cta: string | null; view_seconds: number; reward: number; paid_today: number; cap: number };
type Phase = { kind: 'loading' } | { kind: 'none'; status: string; cap?: number } | { kind: 'ad'; ad: Ad } | { kind: 'done'; status: string; reward?: number; paid?: number; cap?: number };

export default function WatchEarn() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('earn_watch'));
  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [left, setLeft] = useState(0);
  const [busy, setBusy] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [reported, setReported] = useState(false);
  const timer = useRef<ReturnType<typeof setInterval> | null>(null);

  const next = useCallback(async () => {
    setPhase({ kind: 'loading' }); setReporting(false); setReported(false);
    const { data, error } = await supabaseBrowser.rpc('advert_next', { p_placement: 'rewarded' });
    if (error || !data) { setPhase({ kind: 'none', status: 'Advert.error' }); return; }
    if (data.status !== 'Advert.ok') { setPhase({ kind: 'none', status: data.status, cap: data.cap }); return; }
    setPhase({ kind: 'ad', ad: data as Ad });
    setLeft(Number(data.view_seconds) || 15);
  }, []);

  useEffect(() => { void next(); }, [next]);

  // The countdown is what the player sees; the server measures the time again before paying.
  useEffect(() => {
    if (phase.kind !== 'ad') return;
    timer.current = setInterval(() => setLeft((s) => (s > 0 ? s - 1 : 0)), 1000);
    return () => { if (timer.current) clearInterval(timer.current); };
  }, [phase]);

  const collect = async () => {
    if (phase.kind !== 'ad' || busy) return;
    setBusy(true);
    let { data } = await supabaseBrowser.rpc('advert_complete', { p_view: phase.ad.view_id });
    if (data?.status === 'Advert.too_soon') {        // the phone's clock ran a little ahead of the server's
      await new Promise((r) => setTimeout(r, 1500));
      ({ data } = await supabaseBrowser.rpc('advert_complete', { p_view: phase.ad.view_id }));
    }
    setBusy(false);
    if (data?.status === 'Advert.paid') moneyMoved({ credit: Number(data.reward) || 0 });
    setPhase({ kind: 'done', status: data?.status ?? 'Advert.error', reward: data?.reward, paid: data?.paid_today, cap: data?.cap });
  };

  const visit = (ad: Ad) => {
    if (!ad.link_url) return;
    window.open(ad.link_url, '_blank', 'noopener');   // opened in the tap itself, so it is never blocked
    void supabaseBrowser.rpc('advert_click', { p_view: ad.view_id });
  };

  const report = async (reason: string) => {
    if (phase.kind !== 'ad') return;
    setReporting(false); setReported(true);
    await supabaseBrowser.rpc('advert_report', { p_view: phase.ad.view_id, p_reason: reason });
  };

  const words = (status: string, extra: Record<string, string> = {}) => t(`earn_ad_${status.replace('Advert.', '')}`, extra);

  return (
    <Scaffold appBar={<Header title={t('earn_watch')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <p className={styles.lead}>{t('earn_watch_lead')}</p>
        {phase.kind === 'loading' && <div className={styles.skeleton} aria-hidden="true" />}

        {phase.kind === 'none' && <p className={styles.note} role="status">{words(phase.status, { cap: String(phase.cap ?? '') })}</p>}

        {phase.kind === 'ad' && (
          <article className={styles.card} aria-labelledby="ad-title">
            {phase.ad.image_url && <img className={styles.media} src={phase.ad.image_url} alt="" />}
            <p className={styles.by}>{t('earn_ad_from', { name: phase.ad.advertiser })}</p>
            <h2 id="ad-title" className={styles.h}>{phase.ad.title}</h2>
            {phase.ad.body && <p className={styles.body}>{phase.ad.body}</p>}
            <div className={styles.bar} aria-hidden="true">
              <span style={{ width: `${100 - (left / Math.max(phase.ad.view_seconds, 1)) * 100}%` }} />
            </div>
            <p className={styles.meta} aria-live="polite">
              {left > 0 ? t('earn_ad_wait', { s: String(left), reward: String(phase.ad.reward) }) : t('earn_ad_ready', { reward: String(phase.ad.reward) })}
            </p>
            <div className={styles.actions}>
              <button type="button" className={styles.primary} disabled={left > 0 || busy} onClick={() => void collect()}>
                {busy ? t('earn_ad_collecting') : t('earn_ad_collect', { reward: String(phase.ad.reward) })}
              </button>
              {phase.ad.link_url && <button type="button" className={styles.quiet} onClick={() => visit(phase.ad)}>{phase.ad.cta || t('earn_ad_visit')}</button>}
            </div>
            <p className={styles.meta}>{t('earn_ad_today', { n: String(phase.ad.paid_today), cap: String(phase.ad.cap) })}</p>
            {reported ? <p className={styles.meta} role="status">{t('earn_ad_reported')}</p> : reporting ? (
              <div className={styles.actions} role="group" aria-label={t('earn_ad_report_reason')}>
                {(['misleading', 'scam', 'adult', 'offensive'] as const).map((r) => (
                  <button key={r} type="button" className={styles.quiet} onClick={() => void report(r)}>{t(`earn_ad_r_${r}`)}</button>
                ))}
              </div>
            ) : (
              <button type="button" className={styles.quiet} style={{ justifySelf: 'start' }} onClick={() => setReporting(true)}>{t('earn_ad_report')}</button>
            )}
          </article>
        )}

        {phase.kind === 'done' && (
          <>
            <p className={phase.status === 'Advert.paid' ? styles.good : styles.note} role="status">
              {words(phase.status, { reward: String(phase.reward ?? ''), cap: String(phase.cap ?? '') })}
            </p>
            {phase.status === 'Advert.paid' && <p className={styles.meta}>{t('earn_ad_today', { n: String(phase.paid ?? 0), cap: String(phase.cap ?? 0) })}</p>}
            <div className={styles.actions}>
              {phase.status === 'Advert.phone_needed'
                ? <button type="button" className={styles.primary} onClick={() => void nav.push('confirm_phone')}>{t('pcr_add_phone')}</button>
                : <button type="button" className={styles.primary} onClick={() => void next()}>{t('earn_ad_another')}</button>}
            </div>
          </>
        )}
      </div>
    </Scaffold>
  );
}
