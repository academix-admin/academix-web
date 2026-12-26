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
import styles from '../../shared/ads/ads.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * Advert checks (_ads_01; owner 24 Dec 2026: checked before live, reportable after), for administrators. One advert at a
 * time as players would see it, who made it, how it pays, its age limit, and any reports with their reasons. Approve, or
 * Not approved with a reason the advertiser sees (a quick reason chip or typed, the action inside the field).
 */

type Waiting = {
  campaign_id: string; title: string; body: string | null; advertiser: string; owner: string | null; image_url: string | null; link_url: string | null;
  cta: string | null; category: string | null; placement: string; pricing: 'view' | 'tap'; bid: number; min_age: number; max_age: number | null;
  reports: number; review_note: string | null; created_at: string; reasons: string[];
};
type Loaded = { adverts: Waiting[] } | 'denied' | 'failed' | null;
const KEY = 'advert-review-queue';
const QUICK = ['misleading', 'gambling', 'adult', 'scam', 'link'] as const;

export default function AdvertReview() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('ar2_title'));
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow' });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('advert_review_queue');
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Advert.not_allowed') { set('denied'); return; }
      set({ adverts: (data?.adverts ?? []) as Waiting[] });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const [quick, setQuick] = useState<string | null>(null);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState<string | null>(null);

  const list = state && typeof state === 'object' ? state.adverts : null;
  const a = list?.[0] ?? null;

  const decide = async (decision: 'approved' | 'rejected') => {
    if (!a || busy) return;
    const reason = note.trim() || (quick ? t(`ar2_q_${quick}`) : '');
    if (decision === 'rejected' && !reason) return;
    setBusy(true);
    const { data } = await supabaseBrowser.rpc('advert_review', { p_campaign: a.campaign_id, p_decision: decision, p_note: decision === 'rejected' ? reason : null });
    setBusy(false);
    if (data?.status !== 'Advert.reviewed') { setDone(t('ar2_failed')); return; }
    setDone(t(decision === 'approved' ? 'ar2_approved' : 'ar2_rejected'));
    setNote(''); setQuick(null);
    reload();
  };

  const chip = { root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };

  return (
    <Scaffold appBar={<Header title={t('ar2_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page} style={{ maxWidth: 760 }}>
        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.problem}>{t('pc_denied')}</p>}
        {state === 'failed' && <p className={styles.problem}>{t('cf_load_failed')}</p>}
        {done && <p className={styles.good} role="status">{done}</p>}
        {list && list.length === 0 && <div className={styles.empty}><p>{t('ar2_none')}</p></div>}
        {a && (
          <>
            <p className={styles.sub}>{t('ar2_left', { n: String(list!.length) })}</p>
            <div className={styles.preview}>
              <p className={styles.previewTag}>{t('ads_preview_tag', { name: a.advertiser })}{a.owner ? ` · ${a.owner}` : ''}</p>
              {a.image_url ? <img className={styles.media} src={a.image_url} alt="" /> : null}
              <p className={styles.previewTitle}>{a.title}</p>
              {a.body && <p className={styles.previewBody}>{a.body}</p>}
              {a.link_url && <p className={styles.sub} style={{ overflowWrap: 'anywhere' }}>{t('ar2_link')}: {a.link_url}</p>}
              <p className={styles.sub}>
                {a.category ? t(`ads_cat_${a.category}`) : ''} · {t(a.pricing === 'view' ? 'ads_pay_view' : 'ads_pay_tap')} · {Math.round(a.bid).toLocaleString(lang)}
                {' · '}{a.min_age ? `${a.min_age}+` : t('ads_age_all')}
              </p>
            </div>
            {a.reports > 0 && (
              <div className={styles.short} style={{ display: 'grid' }}>
                <p>{t('ar2_reports', { n: String(a.reports) })}</p>
                <p className={styles.sub}>{a.reasons.slice(0, 6).map((r) => t(`earn_ad_r_${r}`)).join(', ')}</p>
              </div>
            )}
            <button type="button" className={styles.primary} disabled={busy} onClick={() => void decide('approved')}>{t('ar2_approve')}</button>
            <section className={styles.section} aria-labelledby="ar2-no">
              <h2 id="ar2-no" className={styles.h2}>{t('ar2_not_approve')}</h2>
              <ChoiceChips<string> ariaLabel={t('ar2_not_approve')} options={QUICK.map((q) => ({ value: q, label: t(`ar2_q_${q}`) }))}
                value={quick} onChange={(v) => { setQuick(v); setNote(''); }} classNames={chip} />
              <TextInput id="ar2-note" name="ar2-note" label={t('ar2_reason')} hint={t('ar2_reason_hint')} value={note} onChange={setNote} maxLength={200}
                classNames={authFieldClasses('default')}
                suffix={<button type="button" className={styles.inline} onMouseDown={(e) => e.preventDefault()} disabled={busy || (!note.trim() && !quick)}
                  onClick={() => void decide('rejected')}>{t('ar2_send')}</button>} />
            </section>
          </>
        )}
      </div>
    </Scaffold>
  );
}
