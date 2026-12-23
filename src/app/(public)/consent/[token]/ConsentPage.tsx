'use client';

import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './consent.module.css';

/**
 * A parent or guardian approves, declines or later withdraws a child's account (D15). Opened from the
 * emailed link; no account needed. The page reads only what the link allows (`guardian_consent_view`):
 * the child's first name and age and the decision so far.
 */

type View = { status: string; state?: 'pending' | 'approved' | 'declined' | 'withdrawn'; child_name?: string; child_age?: number | null; guardian_name?: string | null };

export default function ConsentPage({ token }: { token: string }) {
  const { t } = useLanguage();
  const { theme } = useTheme();
  const [view, setView] = useState<View | null>(null);
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);

  const load = useCallback(async () => {
    setFailed(false);
    const { data, error } = await supabaseBrowser.rpc('guardian_consent_view', { p_token: token });
    if (error) { setFailed(true); return; }
    setView(data as View);
  }, [token]);
  useEffect(() => { void load(); }, [load]);

  const decide = async (decision: 'approve' | 'decline' | 'withdraw') => {
    setProblem(null);
    setBusy(true);
    const { data, error } = await supabaseBrowser.rpc('guardian_consent_decide', { p_token: token, p_decision: decision, p_guardian_name: decision === 'approve' ? name.trim() : null });
    setBusy(false);
    const s = error ? 'error' : String(data?.status ?? 'error');
    if (s === 'Consent.name_needed') { setProblem(t('cp_name_needed')); return; }
    if (s !== 'Consent.done' && s !== 'Consent.already') { setProblem(t('cp_failed')); return; }
    void load();
  };

  const child = view?.child_name || t('cp_your_child');
  const age = view?.child_age ?? null;

  return (
    <main className={styles.page} data-theme-mode={theme}>
      <header className={styles.top}><Link href="/" className={styles.brand}>Academix</Link></header>

      {!view && !failed && <div className={styles.skeleton} aria-hidden="true" />}
      {failed && (
        <section className={styles.card}>
          <p className={styles.lead}>{t('cp_load_failed')}</p>
          <button type="button" className={styles.secondary} onClick={() => void load()}>{t('try_again')}</button>
        </section>
      )}
      {view && (view.status === 'Consent.link_invalid' || view.status === 'Consent.link_expired') && (
        <section className={styles.hero}>
          <h1 className={styles.h1}>{t(view.status === 'Consent.link_expired' ? 'cp_expired_title' : 'cp_invalid_title')}</h1>
          <p className={styles.lead}>{t('cp_invalid_lead')}</p>
        </section>
      )}

      {view?.status === 'Consent.view' && (
        <>
          <section className={styles.hero}>
            <h1 className={styles.h1}>{age !== null ? t('cp_title_age', { name: child, age: String(age) }) : t('cp_title', { name: child })}</h1>
            <p className={styles.lead}>{t('cp_lead')}</p>
          </section>

          <ul className={styles.facts}>
            <li>{t('cp_fact_free')}</li>
            <li>{t('cp_fact_data')}</li>
            <li>{t('cp_fact_withdraw')}</li>
          </ul>
          <p className={styles.small}>
            <Link href="/privacy">{t('cp_privacy')}</Link>{'   '}<Link href="/terms">{t('cp_terms')}</Link>
          </p>

          {view.state === 'pending' && (
            <section className={styles.card}>
              <TextInput id="guardian-name" name="guardian-name" label={t('cp_name_label')} value={name}
                onChange={(v) => { setProblem(null); setName(v); }} maxLength={80} autoComplete="name" disabled={busy}
                classNames={authFieldClasses(problem ? 'error' : 'default')} />
              {problem && <p className={styles.problem} role="alert">{problem}</p>}
              <button type="button" className={styles.primary} disabled={busy || name.trim().length < 2} onClick={() => void decide('approve')}>{t('cp_approve', { name: child })}</button>
              <button type="button" className={styles.secondary} disabled={busy} onClick={() => void decide('decline')}>{t('cp_decline')}</button>
            </section>
          )}
          {view.state === 'approved' && (
            <section className={styles.done} role="status">
              <p className={styles.doneTitle}>{t('cp_approved', { name: child })}</p>
              <p className={styles.small}>{t('cp_approved_help')}</p>
              {problem && <p className={styles.problem} role="alert">{problem}</p>}
              <button type="button" className={styles.secondary} disabled={busy} onClick={() => void decide('withdraw')}>{t('cp_withdraw')}</button>
            </section>
          )}
          {view.state === 'declined' && <section className={styles.done} role="status"><p className={styles.doneTitle}>{t('cp_declined', { name: child })}</p></section>}
          {view.state === 'withdrawn' && <section className={styles.done} role="status"><p className={styles.doneTitle}>{t('cp_withdrawn', { name: child })}</p></section>}
        </>
      )}
    </main>
  );
}
