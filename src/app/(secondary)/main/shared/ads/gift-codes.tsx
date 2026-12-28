'use client';

import { getSiteUrl } from '@/lib/site-url';
import { useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useToast } from '@academix-admin/toast';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { giftEnded } from '@/lib/stacks/effects';
import { withRef } from '@/lib/share/share-link';
import { dialogLayout } from '@/styles/dialog-layout';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ForwardIcon } from '@/components/Icons/Icons';
import flow from '../../quiz-stack/creator-flow.module.css';
import GiftTicket from './gift-ticket';
import { naira } from './use-ad-dashboard';
import { useGifts, type Gift } from './use-gifts';
import styles from './gift.module.css';

/**
 * Your gift codes (_gift_01; owner, 24 Dec 2026: every player can sponsor one). Each is a ticket to send: Share opens the phone's own
 * share sheet with the code and a link that brings a new friend in as yours; End gives back what nobody took. "New gift code" floats
 * (`gift_make`), which comes back here with the new one first.
 */
export default function GiftCodes() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('gift_title'));
  const { data, failed, reload } = useGifts();
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const toast = useToast(), endDialog = useDialog();
  const [ending, setEnding] = useState<Gift | null>(null);
  const [busy, setBusy] = useState(false);
  const [picked, setPicked] = useState<'live' | 'ended' | null>(null);

  const all = data?.gifts ?? [], live = all.filter((g) => g.status === 'live'), ended = all.filter((g) => g.status !== 'live');
  const which = picked ?? (live.length || !ended.length ? 'live' : 'ended'), list = which === 'live' ? live : ended;
  const fresh = !!live[0] && !live[0].claims && Date.now() - Date.parse(live[0].created_at) < 120_000; // just made: say so
  const left = (g: Gift) => { const h = Math.max(1, Math.ceil((Date.parse(g.expires_at) - Date.now()) / 3_600_000)), d = Math.floor(h / 24); return d ? t(d === 1 ? 'gift_left_day' : 'gift_left_days', { n: String(d) }) : t(h === 1 ? 'gift_left_hour' : 'gift_left_hours', { n: String(h) }); };

  const copy = async (text: string) => { try { await navigator.clipboard.writeText(text); toast.show({ id: 'gift-copied', tone: 'success', message: t('gift_copied') }); } catch { /* no clipboard */ } };
  const share = async (g: Gift) => {
    const text = t('gift_share_text', { amount: naira(g.unit, lang), code: g.code }), url = withRef(`${getSiteUrl()}/`, userData?.usersUsername);
    if (!navigator.share) { await copy(`${text} ${url}`); return; }
    try { await navigator.share({ text, url }); } catch { /* they changed their mind */ }
  };
  const end = async () => {
    if (!ending || busy) return;
    setBusy(true);
    const { data: r } = await supabaseBrowser.rpc('gift_end', { p_gift: ending.gift_id });
    setBusy(false); endDialog.close();
    if (r?.status !== 'Gift.ended_by_you') { toast.show({ id: 'gift-end', tone: 'error', message: t('gift_end_failed') }); reload(); return; }
    giftEnded(ending.gift_id, Number(r.returned) || 0);
    toast.show({ id: 'gift-end', tone: 'success', message: t('gift_ended_msg', { amount: naira(r.returned, lang) }) });
  };
  const rest = ending ? (ending.max_claims - ending.claims) * ending.unit : 0;

  return (
    <Scaffold appBar={<Header title={t('gift_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {!data ? (failed ? (
          <div className={flow.state}><p>{t('cf_load_failed')}</p><button type="button" className={flow.quiet} onClick={reload}>{t('try_again')}</button></div>
        ) : <div className={styles.grid} aria-hidden="true"><div className={styles.wait} /><div className={styles.wait} /></div>) : !all.length ? (
          <div className={flow.none}>
            <div className={styles.nonePicture} aria-hidden="true"><FeedScene scene="music" live still /></div>
            <h2>{t('gift_none_title')}</h2>
            <p>{t('gift_none_note')}</p>
          </div>
        ) : (
          <>
            {which === 'live' && fresh && <h2 className={styles.ready} role="status">{t('gift_ready')}</h2>}
            {ended.length > 0 && (
              <div className={`${flow.whose} ${styles.switch}`} role="tablist" aria-label={t('gift_title')}>
                {(['live', 'ended'] as const).map((v) => <button key={v} type="button" role="tab" aria-selected={which === v} onClick={() => setPicked(v)}>{t(`gift_${v}`)}</button>)}
              </div>
            )}
            {!list.length && <p className={flow.note}>{t('gift_none_live')}</p>}
            <ul className={styles.grid}>
              {list.map((g, i) => (
                <li key={g.gift_id}>
                  <GiftTicket code={g.code} unit={g.unit} message={g.message} claims={g.claims} people={g.max_claims} over={g.status !== 'live'} live={i === 0}
                    state={g.status === 'live' ? left(g) : g.returned > 0 ? t('gift_came_back', { amount: naira(g.returned, lang) }) : t('gift_ended')}>
                    {g.status === 'live' && (
                      <div className={styles.actions}>
                        <button type="button" className={styles.share} onClick={() => void share(g)}><ForwardIcon size={20} />{t('gift_share')}</button>
                        <button type="button" className={flow.quiet} onClick={() => void copy(g.code)}>{t('gift_copy')}</button>
                        <button type="button" className={flow.quiet} onClick={() => { setEnding(g); endDialog.open(); }}>{t('gift_end_short')}</button>
                      </div>
                    )}
                  </GiftTicket>
                </li>
              ))}
            </ul>
          </>
        )}
        <FloatingActionSpacer />
        {data && <FloatingAction label={t('gift_new')} onClick={() => nav.push('gift_make')} align="center" wide />}
      </div>
      <endDialog.DialogViewer
        title={t('gift_end_title')} message={ending ? t('gift_end_note', { code: ending.code, amount: naira(rest, lang) }) : ''}
        buttons={[{ text: t('cancel_text'), variant: 'secondary', onClick: () => endDialog.close() }, { text: t('gift_end_short'), variant: 'danger', loading: busy, onClick: () => void end() }]}
        showCancel={false} closeOnBackdrop historyRoute="gift-end" layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
