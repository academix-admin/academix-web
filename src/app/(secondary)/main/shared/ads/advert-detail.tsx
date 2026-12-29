'use client';

import { useState } from 'react';
import { Scaffold, useNav, useLocation, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { dialogLayout } from '@/styles/dialog-layout';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useAdDashboard, naira, amount } from './use-ad-dashboard';
import styles from './ads.module.css';
import { advertChanged } from '@/lib/stacks/effects';

/**
 * One advert (_ads_01): its state (and the reason when not approved), results (people, views, completed, taps, spent),
 * and what can be done: Pause, Run again, End, Change. Params: { id }; the record comes from the dashboard (database).
 */
export default function AdvertDetail() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const location = useLocation();
  const id = (location?.params?.id as string | undefined) ?? null;
  const { state, data, reload } = useAdDashboard();
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const a = data?.adverts.find((x) => x.campaign_id === id) ?? null;
  nav.title(a?.title ?? t('ads_mine_title'));
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState(false);
  const ending = useDialog();

  const setStatus = async (s: 'live' | 'paused' | 'ended') => {
    if (!a || busy) return;
    setBusy(true); setProblem(false);
    const { data: r } = await supabaseBrowser.rpc('advert_my_status', { p_campaign: a.campaign_id, p_status: s });
    setBusy(false);
    if (r?.status !== 'Ads.saved') { setProblem(true); return; }
    advertChanged(a.campaign_id, { status: s });
  };

  const rate = a && a.views > 0 ? Math.round(((a.pricing === 'view' ? a.completed : a.taps) / a.views) * 100) : 0;

  return (
    <Scaffold appBar={<Header title={a?.title ?? t('ads_mine_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {data && !a && <p className={styles.problem}>{t('ads_not_found')}</p>}
        {a && (
          <>
            {a.review_status === 'rejected' && <p className={styles.problem}>{t('ads_rejected_because', { reason: a.review_note ?? '' })}</p>}
            {a.review_status === 'waiting' && <p className={styles.good}>{a.review_note ? t('ads_rechecking') : t('ads_checking_note')}</p>}
            <div className={styles.stats}>
              <div className={styles.stat}><b>{Number(a.people).toLocaleString(lang)}</b><span>{t('ads_stat_people')}</span></div>
              <div className={styles.stat}><b>{Number(a.views).toLocaleString(lang)}</b><span>{t('ads_stat_views')}</span></div>
              <div className={styles.stat}><b>{rate}%</b><span>{t(a.pricing === 'view' ? 'ads_stat_completed' : 'ads_stat_tap_rate')}</span></div>
              <div className={styles.stat}><b><CurrencySymbol size={17} />{amount(a.spent, lang)}</b><span>{t('ads_stat_spent')}</span></div>
            </div>
            <div className={styles.preview}>
              {a.image_url ? <img className={styles.media} src={a.image_url} alt="" /> : null}
              <p className={styles.previewTitle}>{a.title}</p>
              {a.body && <p className={styles.previewBody}>{a.body}</p>}
              <p className={styles.sub}>{t(`ads_cat_${a.category}`)} · {t(a.pricing === 'view' ? 'ads_pay_view' : 'ads_pay_tap')} · {naira(a.bid, lang)}{a.min_age ? ` · ${a.min_age}+` : ''}</p>
            </div>
            {problem && <p className={styles.problem}>{t('ads_save_failed')}</p>}
            <div className={styles.headRow} style={{ justifyContent: 'flex-start', flexWrap: 'wrap' }}>
              <button type="button" className={styles.inline} onClick={() => void nav.push('advertise_page', { id: a.campaign_id })}>{t('ads_change')}</button>
              {a.status === 'live' && <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => void setStatus('paused')}>{t('ads_pause')}</button>}
              {a.status === 'paused' && <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => void setStatus('live')}>{t('ads_run')}</button>}
              {a.status !== 'ended' && <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => ending.open()}>{t('ads_end')}</button>}
            </div>
            <p className={styles.sub}>{t('ads_end_note')}</p>
            <ending.DialogViewer historyRoute="advert-end" title={t('ads_end_ask')} message={t('ads_end_ask_note')} showCancel={false} closeOnBackdrop
              buttons={[{ text: t('cancel_text'), variant: 'secondary', onClick: () => ending.close() }, { text: t('ads_end'), variant: 'danger', onClick: () => { ending.close(); void setStatus('ended'); } }]}
              layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }} />
          </>
        )}
      </div>
    </Scaffold>
  );
}
