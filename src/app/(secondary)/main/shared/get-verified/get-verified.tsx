'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, useNavTitle, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import PageLoading from '@/components/Skeleton/PageLoading';
import Seal from '@/components/Seal/Seal';
import { goodLink, goodNumber, verifyService, type VerifyKind, type VerifyState } from '@/lib/verify/verify-service';
import styles from '../ads/ads.module.css';
import own from './get-verified.module.css';

/**
 * Get verified (Part XI): put your code on your public page, send its link (a business adds its CAC number), and Academix looks.
 * No identity papers are asked for. What you have, what is waiting and why it was a no are all the server's answer (`verify_status`).
 */
type Loaded = { status: 'loading' | 'ready' | 'failed'; data: VerifyState | null };
const KEY = 'verify-status', SCOPE = 'secondary_flow';

export default function GetVerified() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  useNavTitle(t('vf_title'));
  const [state, demand] = useDemandState<Loaded>({ status: 'loading', data: null }, { key: KEY, scope: SCOPE });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const r = await verifyService.status();
      if (r.ok) set({ status: 'ready', data: r.data });
      else if (!get()?.data) set({ status: 'failed', data: null });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const [kind, setKind] = useState<VerifyKind>('person');
  const [link, setLink] = useState('');
  const [number, setNumber] = useState('');
  const [tried, setTried] = useState(false);
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const d = state.data, waiting = d?.request?.status === 'waiting', no = d?.request?.status === 'declined' ? d.request : null;
  // After a no, what they sent comes back into the fields: they fix one thing, not all of it.
  const refused = no?.id ?? null;
  useEffect(() => {
    if (!no) return;
    setKind(no.kind); setLink(no.link.replace(/^https?:\/\//, '')); setNumber(no.number ?? '');
  }, [refused]);
  const badLink = tried && !goodLink(link), badNumber = tried && kind === 'business' && !goodNumber(number);

  const copy = async () => { try { await navigator.clipboard.writeText(d!.code); setCopied(true); } catch { /* it can still be selected */ } };
  const send = async () => {
    setTried(true); setProblem(null);
    if (busy || !goodLink(link) || (kind === 'business' && !goodNumber(number))) return;
    setBusy(true);
    const r = await verifyService.send(kind, link.trim(), number);
    setBusy(false);
    if (r.ok || r.error === 'Verify.waiting' || r.error === 'Verify.already') { setTried(false); reload(); return; }
    const key = ({ 'Verify.bad_link': 'vf_bad_link', 'Verify.bad_number': 'vf_bad_number', 'Verify.too_many': 'vf_too_many', 'Verify.adults_only': 'vf_adults' } as Record<string, string>)[r.error];
    setProblem(t(key ?? 'vf_failed'));
  };
  const withdraw = async () => {
    if (busy) return;
    setBusy(true); const r = await verifyService.withdraw(); setBusy(false);
    if (r.ok) reload(); else setProblem(t('vf_failed'));
  };

  return (
    <Scaffold appBar={<Header title={t('vf_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page} style={{ maxWidth: 640 }}>
        {state.status === 'loading' ? <PageLoading card onRetry={reload} />
          : !d ? <div className={styles.empty}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quietBtn} onClick={reload}>{t('try_again')}</button></div>
          : d.seal ? (
            <section className={own.done}>
              <Seal kind={d.seal} size={64} />
              <h2>{t(d.seal === 'person' ? 'vf_person' : 'vf_business')}</h2>
              <p>{t(d.seal === 'person' ? 'vf_person_body' : 'vf_business_body')}</p>
              <p className={styles.sub}>{t('vf_yes_keep')}</p>
            </section>
          ) : waiting ? (
            <section className={own.done}>
              <span className={own.soon}><Seal kind={d.request!.kind} size={64} /></span>
              <h2>{t('vf_waiting')}</h2>
              <p>{t('vf_waiting_body')}</p>
              <p className={own.sent}>{d.request!.link.replace(/^https?:\/\//, '')}{d.request!.number ? ` · ${d.request!.number}` : ''}</p>
              {problem && <p className={styles.problem} role="status">{problem}</p>}
              <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => void withdraw()}>{t('vf_withdraw')}</button>
            </section>
          ) : !d.adult ? <div className={styles.empty}><p>{t('vf_adults')}</p></div> : (
            <>
              <p className={own.lead}><Seal kind="person" size={26} /><Seal kind="business" size={26} /> {t('vf_lead')}</p>
              {(no || d.ended) && <p className={styles.problem} role="status">{t(no ? `vf_no_${no.reason ?? 'other'}` : d.ended === 'name' ? 'vf_ended_name' : 'vf_ended_examiner')}</p>}
              <ChoiceChips<VerifyKind> label={t('vf_who')} options={[{ value: 'person', label: t('vf_a_person') }, { value: 'business', label: t('vf_a_business') }]} value={kind} onChange={setKind}
                classNames={{ root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn }} />
              <section className={styles.section}>
                <h2 className={styles.h2}>{t('vf_step_code')}</h2>
                <p className={styles.sub}>{t('vf_step_code_body')}</p>
                <div className={own.code}><code>{d.code}</code><button type="button" className={styles.inline} onClick={() => void copy()}>{t(copied ? 'vf_copied' : 'vf_copy')}</button></div>
              </section>
              <section className={styles.section}>
                <TextInput id="vf-link" name="vf-link" label={t('vf_link')} hint={t('vf_link_hint')} value={link} onChange={setLink} keyboardType="url" maxLength={192}
                  helperText={badLink ? t('vf_bad_link') : t('vf_name', { name: d.name })} status={badLink ? 'error' : 'default'} classNames={authFieldClasses(badLink ? 'error' : 'default')} />
                {kind === 'business' && (
                  <TextInput id="vf-number" name="vf-number" label={t('vf_number')} hint={t('vf_number_hint')} value={number} onChange={setNumber} maxLength={16}
                    helperText={badNumber ? t('vf_bad_number') : undefined} status={badNumber ? 'error' : 'default'} classNames={authFieldClasses(badNumber ? 'error' : 'default')} />
                )}
                {problem && <p className={styles.problem} role="status">{problem}</p>}
                <button type="button" className={styles.primary} disabled={busy} onMouseDown={(e) => e.preventDefault()} onClick={() => void send()}>{t(busy ? 'vf_sending' : 'vf_send')}</button>
              </section>
            </>
          )}
      </div>
    </Scaffold>
  );
}
