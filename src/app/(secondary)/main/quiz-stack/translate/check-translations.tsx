'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import FeedScene from '@/components/FeedScene/FeedScene';
import flow from '../creator-flow.module.css';
import SourceCard from './source-card';
import { ask } from './ask';
import { type Hand } from './translation';
import styles from './translate.module.css';

/**
 * Check translations (owner, 27 Dec 2026): a reviewer reads both languages side by side and approves, or sends it back with a reason the
 * translator reads. Approving is what puts the new language in front of players. Only their own sign-up language comes here.
 */
const SCOPE = 'secondary_flow';

export default function CheckTranslations() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('cb_translations'));
  const me = userData?.usersId ?? '', key = `translate-check:${me}`;
  const [hand, demand, setHand] = useDemandState<Hand | 'failed' | null>(null, { key, scope: SCOPE, deps: [me] });
  const [busy, setBusy] = useState<'yes' | 'no' | 'skip' | null>(null);
  const [back, setBack] = useState(false);
  const [reason, setReason] = useState('');
  const [said, setSaid] = useState<{ bad: boolean; words: string } | null>(null);
  const load = useCallback(() => demand(async ({ get, set }) => { set((await ask<Hand>('translate_check_next')) ?? get() ?? 'failed'); }), [demand]);
  useEffect(() => { if (me) load(); }, [me, load]);

  const h = hand && hand !== 'failed' ? hand : null, item = h?.item;
  const next = async (skip?: string) => { const n = await ask<Hand>('translate_check_next', skip ? { p_skip: skip } : {}); setBack(false); setReason(''); setHand(n ?? 'failed'); document.querySelector('[data-check-top]')?.scrollIntoView({ block: 'end' }); };
  const decide = async (ok: boolean) => {
    if (busy || !item) return;
    if (!ok && reason.trim().length < 3) { setSaid({ bad: true, words: t('tr_need_reason') }); return; }
    setBusy(ok ? 'yes' : 'no'); setSaid(null);
    const r = await ask('translate_decide', { p_id: item.translation_id, p_ok: ok, p_reason: ok ? null : reason.trim() });
    const words = r?.status === 'Translate.approved' ? 'tr_ok' : r?.status === 'Translate.refused' ? 'tr_returned' : r && r.status !== 'Translate.reason' ? 'tr_gone' : null;
    if (words) { await next(); setSaid({ bad: words === 'tr_gone', words: t(words) }); } else setSaid({ bad: true, words: t('tr_failed') });
    setBusy(null);
  };
  const skip = async () => { if (busy || !item) return; setBusy('skip'); setSaid(null); await next(item.translation_id); setBusy(null); };

  return (
    <Scaffold appBar={<Header title={t('cb_translations')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page} data-check-top>
        {hand === 'failed' ? (
          <div className={flow.state}><p>{t('cf_load_failed')}</p><button type="button" className={flow.quiet} onClick={() => { StateStack.core.resetDemand(SCOPE, key); load(); }}>{t('try_again')}</button></div>
        ) : !h ? <div className={styles.wait} aria-hidden="true" />
        : h.status === 'Translate.not_checker' ? <div className={flow.state}><p>{t('tr_not_checker')}</p></div>
        : (
          <>
            {said && !said.bad && <p className={styles.said} role="status">{said.words}</p>}
            {!item ? (
              <div className={styles.none}><div aria-hidden="true"><FeedScene scene="world" live still /></div><h2>{t(h.waiting ? 'tr_only_skipped' : 'tr_all_checked')}</h2>
                {h.waiting ? <button type="button" className={flow.quiet} onClick={() => void next()}>{t('try_again')}</button> : <p>{t('tr_all_checked_note')}</p>}
              </div>
            ) : (
              <div className={styles.work}>
                <SourceCard item={item} />
                <div className={styles.form}>
                  <section className={styles.done} aria-label={item.into_name}>
                    <h3>{item.into_name}</h3><p lang={item.into}>{item.words.text}</p>
                    {item.source.options.length > 0 && <ul>{item.source.options.map((o) => <li key={o.id}><span lang={item.from}>{o.text}</span><b lang={item.into}>{item.words.options?.[o.id]}</b></li>)}</ul>}
                    {item.words.why && <><h3>{t('tr_why')}</h3><p className={styles.plain} lang={item.from}>{item.source.why}</p><p className={styles.plain} lang={item.into}><b>{item.words.why}</b></p></>}
                  </section>
                  {back && (
                    <>
                      <div className={styles.chips} role="group" aria-label={t('tr_need_reason')}>{['meaning', 'spelling', 'language', 'answers'].filter((k) => k !== 'answers' || item.source.options.length > 0).map((k) => {
                        const words = t(`tr_r_${k}`);
                        return <button key={k} type="button" aria-pressed={reason === words} onClick={() => { setReason(words); setSaid(null); }}>{words}</button>;
                      })}</div>
                      <label className={styles.field}>{t('tr_reason')}<input className={styles.input} maxLength={200} value={reason} onChange={(e) => { setReason(e.target.value); setSaid(null); }} /></label>
                    </>
                  )}
                  {said?.bad && <p className={styles.problem} role="alert">{said.words}</p>}
                  <div className={styles.foot}>
                    <button type="button" className={styles.quiet} disabled={!!busy} onClick={() => { setBack(!back); setSaid(null); }}>{t(back ? 'tr_keep' : 'tr_send_back')}</button>
                    <button type="button" className={styles.quiet} disabled={!!busy} onClick={() => void skip()}>{t('tr_skip')}</button>
                  </div>
                  <FloatingActionSpacer />
                </div>
              </div>
            )}
          </>
        )}
        {item && <FloatingAction label={t(back ? 'tr_send_back' : 'tr_approve')} onClick={() => void decide(!back)} align="center" wide loading={busy === 'yes' || busy === 'no'} />}
      </div>
    </Scaffold>
  );
}
