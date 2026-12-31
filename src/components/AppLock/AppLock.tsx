'use client';

import React, { useCallback, useEffect, useRef, useState } from 'react';
import { PinInput, Keypad } from '@academix-admin/pin-input';
import { useDialog } from '@academix-admin/dialog-viewer';
import Image from 'next/image';
import dynamic from 'next/dynamic';
import { useAuthContext } from '@/providers/AuthProvider';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { fetchWithTimeout } from '@/utils/timeout';
import { hardLocalSignOut } from '@/utils/checkers';
import styles from './AppLock.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import type { LockContact } from './LockForgot';
import { pinAnswered, pinRefusal } from '@/app/(secondary)/main/profile-stack/pin-management/pin-flow';

// The lock is on every page; what puts a forgotten PIN right is loaded when it is asked for.
const LockForgot = dynamic(() => import('./LockForgot'), { ssr: false });

/**
 * AppLock — fintech idle app-lock (Workstream G1).
 *
 * Supabase's free plan issues non-expiring sessions, so a signed-in device stays authenticated
 * indefinitely. This overlays a PIN gate after a period of inactivity WITHOUT signing the user
 * out: the session is untouched; we just cover the UI until the 6-digit money PIN is re-entered
 * (verified server-side via /api/pin/verify, which enforces the same 5-attempt/15-min lockout).
 *
 * Only active when signed in with a loaded profile. `last-active` is persisted so returning from
 * a long background (or a reload) re-locks immediately. A PIN-less account is never trapped.
 */

const IDLE_MS = 10 * 60 * 1000; // lock after 10 minutes idle
const TOUCH_MS = 60 * 1000; // heartbeat to the server gate at most once a minute
const LAST_ACTIVE_KEY = 'ax:last-active';
const ACTIVITY_EVENTS = ['pointerdown', 'keydown', 'touchstart', 'click', 'scroll'] as const;
const UNLOCK_GRACE_MS = 5000; // ignore gate refusals this soon after a successful PIN
const PIN_VERIFY_URL = 'https://fz0b8vmhba.execute-api.eu-north-1.amazonaws.com/prod/pin/verify';

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export function AppLock({ children }: { children: React.ReactNode }) {
  const { hasValidSession, userData } = useAuthContext();
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const active = hasValidSession && !!userData;

  const [locked, setLocked] = useState(false);
  const [value, setValue] = useState('');
  const [reveal, setReveal] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const lockedRef = useRef(false);
  // A forgotten PIN: where its code goes, while that is being put right on this screen (LockForgot).
  const [forgot, setForgot] = useState<LockContact | null>(null);
  const openForgot = useCallback(async () => {
    const { data } = await supabaseBrowser.auth.getSession();
    const { email, phone } = data.session?.user ?? {};
    if (email) setForgot({ channel: 'UserLoginType.email', value: email });
    else if (phone) setForgot({ channel: 'UserLoginType.phone', value: phone.startsWith('+') ? phone : `+${phone}` });
    else setError(t('lock_generic_error'));
    setValue('');
  }, [t]);
  // A gate refusal that lands within UNLOCK_GRACE_MS of a successful PIN belongs to a request that
  // was already in flight when the lock cleared — re-raising the overlay for it would undo a
  // correct PIN. Safe to ignore: session_unlock has just pushed the server window a full idle
  // period out, so a genuine re-lock cannot happen this soon.
  const lastUnlockRef = useRef(0);

  const setLockedState = useCallback((v: boolean) => {
    lockedRef.current = v;
    // Read by the session-gate interceptor: it only parks a refused request while a human can
    // still clear the lock (see isLockOverlayUp in lib/supabase/client.tsx).
    try {
      if (v) document.documentElement.dataset.axLocked = '1';
      else delete document.documentElement.dataset.axLocked;
    } catch { /* ignore */ }
    setLocked(v);
    if (!v) setForgot(null);
  }, []);

  const unlock = useCallback(() => {
    setValue(''); setError(''); setBusy(false);
    try { localStorage.setItem(LAST_ACTIVE_KEY, String(Date.now())); } catch { /* ignore */ }
    lastUnlockRef.current = Date.now();
    setLockedState(false);
    // Lets sections that got a 423 (session_gate refusing requests while locked) and are stuck
    // showing their own error/empty state retry now that requests will actually go through again —
    // otherwise nothing local ever tells them the lock cleared.
    window.dispatchEvent(new CustomEvent('ax:app-unlocked'));
  }, [setLockedState]);

  // Escape hatch on the lock screen — confirm, then sign out (local scope so it never hangs; the
  // redirect guard sends this device to login). Lets a user who can't recall their PIN leave.
  const signOutDialog = useDialog();
  const [signingOut, setSigningOut] = useState(false);
  const openSignOutConfirm = useCallback(() => {
    signOutDialog.open(
      <div style={{ textAlign: 'center' }}>
        <p>{t('confirm_sign_out')}</p>
      </div>
    );
  }, [signOutDialog, t]);
  const confirmSignOutFromLock = useCallback(async () => {
    setSigningOut(true);
    // hardLocalSignOut caps the (possibly-hanging) signOut AND force-removes the sb-* token so a stale
    // session can't bounce this device back into the app, then hard-navigate to /login.
    await hardLocalSignOut();
    window.location.replace('/login');
  }, []);

  // Typing a fresh PIN after a failure clears the stale error immediately.
  const onPinChange = useCallback((v: string) => {
    setValue(v);
    setError((prev) => (prev ? '' : prev));
  }, []);

  // A lock belongs to the session it was raised for.
  useEffect(() => { if (!hasValidSession) setLockedState(false); }, [hasValidSession, setLockedState]);

  // ─── Inactivity tracking ────────────────────────────────────────────────
  useEffect(() => {
    if (!active) { setLockedState(false); return; }

    let idleTimer: number | undefined;
    let lastWrite = 0;
    let lastTouch = 0;
    const mark = () => {
      const now = Date.now();
      if (now - lastWrite > 5000) { lastWrite = now; try { localStorage.setItem(LAST_ACTIVE_KEY, String(now)); } catch { /* ignore */ } }
    };
    // Heartbeat: slide the SERVER idle window on genuine user activity (throttled). The server gate is
    // the source of truth for app-lock; this keeps an actively-used session unlocked. No-ops when the
    // session is already locked/revoked server-side (session_touch checks the gate).
    const touch = () => {
      const now = Date.now();
      if (now - lastTouch > TOUCH_MS) { lastTouch = now; supabaseBrowser.rpc('session_touch').then(() => {}, () => {}); }
    };
    const arm = () => { window.clearTimeout(idleTimer); idleTimer = window.setTimeout(() => setLockedState(true), IDLE_MS); };
    const onActivity = () => { if (lockedRef.current) return; mark(); touch(); arm(); };
    const lockIfStale = () => {
      if (lockedRef.current) return;
      let last = 0; try { last = Number(localStorage.getItem(LAST_ACTIVE_KEY) || 0); } catch { /* ignore */ }
      if (last && Date.now() - last > IDLE_MS) setLockedState(true);
    };

    // A sign-in newer than the last-activity stamp IS the latest activity. The stamp outlives the
    // session on this device, so without this a fresh sign-in (Google on a phone, 20 Dec) on a device
    // idle for over IDLE_MS locked at once, before the person had done anything, and the unlock
    // right after an OAuth sign-in went through the token-refresh retries that ended on /login.
    // The sign-in check runs BEFORE the idle check, so a fresh sign-in never flashes the lock.
    let cancelled = false;
    void (async () => {
      try {
        const { data } = await supabaseBrowser.auth.getSession();
        const signedIn = Date.parse(data.session?.user?.last_sign_in_at ?? '') || 0;
        let last = 0; try { last = Number(localStorage.getItem(LAST_ACTIVE_KEY) || 0); } catch { /* ignore */ }
        if (signedIn > last) { try { localStorage.setItem(LAST_ACTIVE_KEY, String(Date.now())); } catch { /* ignore */ } }
      } catch { /* no session answer: fall back to the stamp alone */ }
      if (cancelled) return;
      lockIfStale();             // returning after a long background / reload → lock now
      if (!lockedRef.current) { mark(); arm(); }
    })();

    const onVisible = () => { if (document.visibilityState === 'visible') lockIfStale(); };
    ACTIVITY_EVENTS.forEach((e) => window.addEventListener(e, onActivity, { passive: true }));
    document.addEventListener('visibilitychange', onVisible);
    window.addEventListener('focus', onVisible);

    return () => {
      cancelled = true;
      window.clearTimeout(idleTimer);
      ACTIVITY_EVENTS.forEach((e) => window.removeEventListener(e, onActivity));
      document.removeEventListener('visibilitychange', onVisible);
      window.removeEventListener('focus', onVisible);
    };
  }, [active, setLockedState]);

  // ─── Server-driven lock ─────────────────────────────────────────────────
  // If the session gate refuses a request with AX_APP_LOCKED (client fetch interceptor broadcasts
  // `ax:app-locked`), force the overlay up — even if the DOM overlay was tampered with, the request
  // already failed server-side and only a fresh PIN (which extends the server window) clears it.
  //
  // Gated on `hasValidSession` alone, NOT `active` (which also requires `userData` to be loaded):
  // the very first request after login — fetching userData itself — can be the one that gets
  // refused, and requiring userData first would mean the overlay can never appear for exactly that
  // case (the call that would satisfy the gate is the call the gate is blocking). The event detail's
  // `accountExists` (BackendSessionGateError, single-source via domain-types) is the server's own
  // answer to whether this is a real, previously-authenticated account — trust it directly instead
  // of re-deriving the same judgment from local state.
  useEffect(() => {
    if (!hasValidSession) return;
    const onLocked = (e: Event) => {
      const accountExists = (e as CustomEvent<{ accountExists?: boolean }>).detail?.accountExists;
      if (Date.now() - lastUnlockRef.current < UNLOCK_GRACE_MS) return; // stale, see lastUnlockRef
      if (accountExists) setLockedState(true);
    };
    window.addEventListener('ax:app-locked', onLocked);
    return () => window.removeEventListener('ax:app-locked', onLocked);
  }, [hasValidSession, setLockedState]);

  // ─── Verify entered PIN ─────────────────────────────────────────────────
  const verify = useCallback(async (pin: string) => {
    setBusy(true); setError('');
    // Right after login — especially OAuth/Google — the freshly-issued access token can be briefly
    // rejected by the API Gateway authorizer while it propagates. That denial (401/403) used to surface
    // as a "network error" and made a correct PIN look wrong until the user retried. Retry a few times,
    // refreshing the session between attempts, so we ride out that window before showing any error.
    // Transport failures (DNS flap, dropped connection) get a real backoff budget — ~9s — because a
    // few seconds of flakiness is enough to fail an unlock, and unlock is the one action with no
    // graceful recovery (session_unlock is service_role-only, so this endpoint is the ONLY way in).
    // Auth rejections keep a short backoff: that covers a fresh token still propagating to the API
    // Gateway authorizer, which settles in well under a second. See ACADEMIX_PLAN Part V, S11.
    const MAX_ATTEMPTS = 6;
    const TRANSPORT_BACKOFF_MS = [400, 800, 1600, 3000, 4000];
    const AUTH_BACKOFF_MS = [300, 600, 900, 1200, 1500];
    const backoff = (table: number[], attempt: number) =>
      table[Math.min(attempt, table.length - 1)];
    try {
      for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
        const isLast = attempt === MAX_ATTEMPTS - 1;

        let token: string | undefined;
        try {
          const { data } = await supabaseBrowser.auth.getSession();
          token = data.session?.access_token;
          if (!token && attempt > 0) {
            const refreshed = await supabaseBrowser.auth.refreshSession();
            token = refreshed.data.session?.access_token;
          }
        } catch { /* no token this round — the request will 401 and we retry */ }

        let res: Response;
        try {
          res = await fetchWithTimeout(PIN_VERIFY_URL, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token ?? ''}` },
            body: JSON.stringify({ pin }),
          }, 15000, 'PIN verification');
        } catch {
          // Real network/timeout failure — back off and retry a couple times before giving up.
          if (!isLast) { await sleep(backoff(TRANSPORT_BACKOFF_MS, attempt)); continue; }
          setError(t('lock_network_error')); setValue(''); return;
        }

        // The gateway rejected the token (not yet valid post-login): refresh the session and retry. A 401 or 403 from the PIN service
        // itself is its answer, a wrong or locked PIN, and is never sent again (pinAnswered).
        const json = await res.json().catch(() => ({}));
        if ((res.status === 401 || res.status === 403) && !pinAnswered(json)) {
          try { await supabaseBrowser.auth.refreshSession(); } catch { /* ignore */ }
          if (!isLast) { await sleep(backoff(AUTH_BACKOFF_MS, attempt)); continue; }
          setError(t('lock_network_error')); setValue(''); return;
        }

        if (json.success || json.not_set) { unlock(); return; } // not_set: never trap a PIN-less account
        if (json.code === 'AX_SESSION_REVOKED') { window.dispatchEvent(new CustomEvent('ax:session-revoked')); return; } // signed out elsewhere
        const why = pinRefusal(res.status, json);
        setError(why.kind === 'locked' ? t('sec_pin_locked', { time: new Date(why.until).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' }) })
          : why.kind === 'wrong' ? t(why.left === 1 ? 'sec_pin_wrong_one' : 'sec_pin_wrong', { n: String(why.left) }) : t('lock_generic_error'));
        setValue('');
        return;
      }
    } finally {
      setBusy(false);
    }
  }, [unlock, t, lang]);

  useEffect(() => {
    if (locked && value.length === 6 && !busy) verify(value);
  }, [locked, value, busy, verify]);

  return (
    <>
      {children}
      {/* `hasValidSession`, not `active`: with no profile on this device yet, the profile is what the lock is refusing. */}
      {hasValidSession && locked && (
        <div
          className={`${styles.overlay} ${theme === 'dark' ? styles.dark : styles.light}`}
          role="dialog"
          aria-modal="true"
          aria-label="App locked"
        >
          <div className={styles.lockHeader}>
            {forgot ? <button type="button" className={styles.lockBack} onClick={() => setForgot(null)}>{t('back')}</button> : <Image
              src="/assets/image/academix-logo.png"
              alt="Academix"
              width={36}
              height={36}
              className={styles.lockLogo}
              priority
            />}
            <button
              type="button"
              className={styles.lockSignOut}
              onClick={openSignOutConfirm}
              disabled={busy || signingOut}
            >
              {t('sign_out')}
            </button>
          </div>

          {forgot ? <LockForgot contact={forgot} onOpen={unlock} /> : <>
          <div className={styles.top}>
            <h2 className={styles.title}>{t('lock_enter_pin')}</h2>
            <p className={styles.subtitle}>{t('lock_subtitle')}</p>

            <PinInput
              length={6}
              value={value}
              onChange={onPinChange}
              mask
              revealed={reveal}
              autoFocus={false}
              disabled={busy}
              classNames={{ container: `${styles.pinContainer} ${reveal ? '' : styles.hidden}`, input: styles.pinBox }}
            />

            <div className={styles.statusLine} aria-live="polite">
              {busy ? (
                <span className={styles.status}>
                  <span className={styles.spinner} aria-hidden="true" />
                  {t('lock_verifying')}
                </span>
              ) : (
                <span className={`${styles.error} ${error ? '' : styles.errorHidden}`}>{error || ' '}</span>
              )}
            </div>
            <button type="button" className={styles.link} disabled={busy} onClick={() => void openForgot()}>{t('sec_pin_forgot')}</button>
          </div>

          <div className={styles.keypadSection}>
            <Keypad
              value={value}
              onChange={onPinChange}
              length={6}
              disabled={busy}
              showMaskToggle
              revealed={reveal}
              onToggleReveal={setReveal}
              classNames={{
                keypad: styles.keypad,
                grid: styles.keypadGrid,
                button: styles.key,
                backspace: styles.keyMuted,
                toggle: styles.keyMuted,
              }}
            />
          </div>
          </>}

          {userData?.usersUsername && (
            <div className={styles.lockUsername}>{userData.usersUsername}</div>
          )}
        </div>
      )}

      <signOutDialog.DialogViewer
        title={t('sign_out')}
        buttons={[
          {
            text: signingOut ? '' : t('yes_text'),
            variant: 'primary',
            loading: signingOut,
            onClick: async () => { await confirmSignOutFromLock(); },
          },
          {
            text: t('no_text'),
            variant: 'secondary',
            disabled: signingOut,
            onClick: () => signOutDialog.close(),
          },
        ]}
        showCancel={false}
        closeOnBackdrop={!signingOut}
        zIndex={2147483647}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </>
  );
}
