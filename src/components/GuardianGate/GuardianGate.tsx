'use client';

import { useCallback, useEffect, useState } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { TextInput } from '@academix-admin/forms';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser, GUARDIAN_CONSENT_EVENT } from '@/lib/supabase/client';
import AuthShell, { AuthHeading, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import styles from './GuardianGate.module.css';

/**
 * A parent's or guardian's approval for an account under 18 (D15, launch gate 6.2b). The server holds the
 * account (`_consent_01`: the pre-request hook answers AX_GUARDIAN_CONSENT, the Lambdas Consent.required);
 * this screen covers the signed-in pages until the approval lands. The child types the guardian's email;
 * the link goes only to that inbox. Re-read when the page comes back into view and when the server says
 * the account is held, never on a timer.
 */

type Status = { status: string; needed?: boolean; state?: 'none' | 'pending' | 'approved' | 'declined' | 'withdrawn'; email?: string; resend_at?: string | null };
const KEY = 'guardian-consent';
const SCOPE = 'global';

export default function GuardianGate({ children }: { children: React.ReactNode }) {
  const pathname = usePathname() ?? '';
  const { userData } = useUserData();
  const guarded = /^\/(main|quiz)(\/|$)/.test(pathname);
  const [state, demand] = useDemandState<Status | null>(null, { key: KEY, scope: SCOPE, deps: [userData?.usersId] });

  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('guardian_consent_status');
      if (!error && data) set(data as Status);
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);

  useEffect(() => { if (userData && guarded) load(); }, [userData, guarded, load]);
  useEffect(() => {
    const onHeld = () => reload();
    const onVisible = () => { if (document.visibilityState === 'visible' && state?.needed) reload(); };
    window.addEventListener(GUARDIAN_CONSENT_EVENT, onHeld);
    document.addEventListener('visibilitychange', onVisible);
    return () => { window.removeEventListener(GUARDIAN_CONSENT_EVENT, onHeld); document.removeEventListener('visibilitychange', onVisible); };
  }, [reload, state?.needed]);

  if (!guarded || !userData || !state?.needed) return <>{children}</>;
  return <GuardianScreen status={state} onChanged={reload} />;
}

function GuardianScreen({ status, onChanged }: { status: Status; onChanged: () => void }) {
  const { t, lang } = useLanguage();
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [editing, setEditing] = useState(status.state !== 'pending');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const resendAt = status.resend_at ? new Date(status.resend_at).getTime() : 0;
  const waitSec = Math.max(0, Math.ceil((resendAt - now) / 1000));

  // A countdown for "Send again" only while it is counting; it stops itself at zero.
  useEffect(() => {
    if (waitSec <= 0) return;
    const id = window.setTimeout(() => setNow(Date.now()), 1000);
    return () => window.clearTimeout(id);
  }, [waitSec, now]);

  const send = async (to: string) => {
    setProblem(null);
    setBusy(true);
    const { data, error } = await supabaseBrowser.rpc('guardian_consent_request', { p_email: to, p_locale: lang });
    setBusy(false);
    const s = error ? 'error' : String(data?.status ?? 'error');
    if (s === 'Consent.sent') { setEditing(false); setEmail(''); onChanged(); return; }
    if (s === 'Consent.not_needed') { onChanged(); return; }
    setProblem(t(({ 'Consent.bad_email': 'gc_bad_email', 'Consent.own_email': 'gc_own_email', 'Consent.wait': 'gc_wait', 'Consent.too_many': 'gc_too_many' } as Record<string, string>)[s] ?? 'gc_failed'));
  };

  const signOut = async () => {
    await supabaseBrowser.auth.signOut({ scope: 'local' }).catch(() => {});
    router.replace('/welcome');
  };

  const lead = status.state === 'declined' ? t('gc_declined') : status.state === 'withdrawn' ? t('gc_withdrawn') : t('gc_lead');

  return (
    <AuthShell showBack={false} busy={busy}>
      <AuthHeading title={t('gc_title')} subtitle={lead} />
      {!editing && status.state === 'pending' ? (
        <div className={styles.sent} role="status">
          <p className={styles.sentLine}>{t('gc_sent', { email: status.email ?? '' })}</p>
          <p className={styles.small}>{t('gc_sent_help')}</p>
          <button type="button" className={authStyles.primary} onClick={onChanged}>{t('gc_check')}</button>
          <div className={styles.links}>
            <button type="button" className={authStyles.linkButton} disabled={waitSec > 0 || busy} onClick={() => setEditing(true)}>
              {waitSec > 0 ? t('gc_resend_in', { s: String(waitSec) }) : t('gc_change')}
            </button>
          </div>
        </div>
      ) : (
        <form className={authStyles.form} onSubmit={(e) => { e.preventDefault(); if (email.trim()) void send(email.trim()); }}>
          <TextInput
            id="guardian-email"
            name="guardian-email"
            type="email"
            label={t('gc_email_label')}
            hint={t('gc_email_hint')}
            value={email}
            onChange={(v) => { setProblem(null); setEmail(v); }}
            autoComplete="off"
            disabled={busy}
            suffix={<button type="submit" className={authStyles.fieldAction} disabled={!email.trim() || busy || waitSec > 0}>{t('gc_send')}</button>}
            classNames={authFieldClasses(problem ? 'error' : 'default')}
          />
          {problem && <p className={styles.problem} role="alert">{problem}</p>}
        </form>
      )}
      <p className={authStyles.footer}>
        <button type="button" className={authStyles.linkButton} onClick={() => void signOut()} disabled={busy}>{t('gc_sign_out')}</button>
      </p>
    </AuthShell>
  );
}
