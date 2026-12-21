'use client';

import React, { useCallback, useEffect, useState } from 'react';
import { useDeviceSessions, type DevicePlace } from '@/lib/stacks/device-sessions-stack';
import { ComputerIcon, PhoneIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import styles from './SessionManager.module.css';

/**
 * SessionManager — active-device / session control (Workstream G2).
 *
 * The data lives in useDeviceSessions (state-stack); this is the view. Lists the user's Supabase sessions (device from user_agent, geolocated IP, last-active,
 * current badge) via the SECURITY DEFINER RPC `get_my_sessions`, and revokes a specific device
 * (`revoke_my_session` → deletes the session; refresh tokens cascade) or all other devices
 * (`auth.signOut({ scope: 'others' })`). Styled with the profile theme variables.
 */

// NOTE on iOS: Chrome/Firefox/Edge use CriOS/FxiOS/EdgiOS and ALSO contain "Safari", so those
// must be matched BEFORE Safari or every iOS browser looks like Safari.
function describeDevice(ua: string | null): string {
  if (!ua) return 'Unknown device';
  const os =
    /iPhone|iPad|iPod/i.test(ua) ? 'iOS'
      : /Android/i.test(ua) ? 'Android'
        : /Windows/i.test(ua) ? 'Windows'
          : /CrOS/i.test(ua) ? 'ChromeOS'
            : /Mac OS X|Macintosh/i.test(ua) ? 'macOS'
              : /Linux/i.test(ua) ? 'Linux' : '';
  const browser =
    /EdgiOS|EdgA|Edg\//i.test(ua) ? 'Edge'
      : /CriOS|Chrome\//i.test(ua) ? 'Chrome'
        : /FxiOS|Firefox\//i.test(ua) ? 'Firefox'
          : /OPiOS|OPR\/|Opera/i.test(ua) ? 'Opera'
            : /Safari\//i.test(ua) ? 'Safari' : 'Browser';
  return [browser, os].filter(Boolean).join(' · ');
}

/** A phone or a computer, for the row's icon. */
function isPhone(ua: string | null): boolean {
  return !!ua && /iPhone|iPod|Android.*Mobile|Mobile/i.test(ua);
}

function placeOf(loc?: DevicePlace): string {
  if (!loc) return '';
  return [loc.city, loc.country].filter(Boolean).join(', ');
}

export function SessionManager({ onRegisterRefresh }: { onRegisterRefresh?: (refresh: () => Promise<void>) => void } = {}) {
  const { t } = useLanguage();
  const { state, reload, revokeOne, revokeOthers } = useDeviceSessions();
  const { sessions, places, error: loadError } = state;
  const [error, setError] = useState('');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [busyAll, setBusyAll] = useState(false);

  const rel = useCallback((iso: string | null): string => {
    if (!iso) return '';
    const diff = Date.now() - new Date(iso).getTime();
    const m = Math.floor(diff / 60000);
    if (m < 1) return t('active_now') || 'active now';
    const value = m < 60 ? `${m}m` : m < 1440 ? `${Math.floor(m / 60)}h` : `${Math.floor(m / 1440)}d`;
    return (t('time_ago', { value }) || `${value} ago`).replace('{value}', value);
  }, [t]);

  // Expose reload to the page header (refresh button), matching the redeem-codes pattern.
  useEffect(() => { onRegisterRefresh?.(reload); }, [onRegisterRefresh, reload]);

  const onRevokeOne = useCallback(async (id: string) => {
    setBusyId(id); setError('');
    const ok = await revokeOne(id);
    if (!ok) setError(t('could_not_logout_device') || 'Could not log out that device.');
    setBusyId(null);
  }, [revokeOne, t]);

  const onRevokeOthers = useCallback(async () => {
    setBusyAll(true); setError('');
    const ok = await revokeOthers();
    if (!ok) setError(t('could_not_logout_others') || 'Could not log out other devices.');
    setBusyAll(false);
  }, [revokeOthers, t]);

  const others = (sessions ?? []).filter((s) => !s.is_current);

  return (
    <div className={styles.section}>
      <h3 className={styles.heading}>{t('active_devices') || 'Active devices'}</h3>
      <p className={styles.subtext}>{t('devices_subtitle') || "Where you're signed in. Log out any device you don't recognise."}</p>

      {/* Exactly one status view at a time (data > loading > error > empty). A reload keeps the list. */}
      {sessions === null && !loadError ? (
        <LoadingView text={t('loading') || 'Loading…'} />
      ) : sessions === null || (loadError && sessions.length === 0) ? (
        <ErrorView
          text={t('could_not_load_devices') || 'Could not load your devices.'}
          buttonText={t('try_again') || 'Try Again'}
          onButtonClick={reload}
        />
      ) : sessions.length === 0 ? (
        <NoResultsView
          text={t('no_sessions') || 'No active sessions found.'}
          buttonText={t('try_again') || 'Try Again'}
          onButtonClick={reload}
        />
      ) : (
        <>
          <ul className={styles.list}>
            {sessions.map((s) => (
              <li key={s.id} className={styles.row}>
                <span className={styles.deviceIcon} aria-hidden="true">
                  {isPhone(s.user_agent) ? <PhoneIcon /> : <ComputerIcon />}
                </span>
                <div className={styles.info}>
                  <div className={styles.deviceLine}>
                    <span className={styles.device}>{s.device_name || describeDevice(s.user_agent)}</span>
                    {s.is_current && <span className={styles.currentBadge}>{t('this_device') || 'This device'}</span>}
                  </div>
                  <div className={styles.meta}>
                    {[placeOf(s.ip ? places[s.ip] : undefined), s.ip, rel(s.refreshed_at || s.created_at)]
                      .filter(Boolean)
                      .join(' · ')}
                  </div>
                </div>
                {/* Quiet: logging out one device you recognise is routine, not danger (5.4b). */}
                {!s.is_current && (
                  <button
                    type="button"
                    className={styles.logoutBtn}
                    onClick={() => onRevokeOne(s.id)}
                    disabled={busyId === s.id || busyAll}
                  >
                    {busyId === s.id ? '…' : (t('log_out') || 'Log out')}
                  </button>
                )}
              </li>
            ))}
          </ul>

          {/* Action (revoke) errors are shown alongside the list only. */}
          {error && <p className={styles.error}>{error}</p>}

          {others.length > 0 && (
            <button type="button" className={styles.logoutAllBtn} onClick={onRevokeOthers} disabled={busyAll}>
              {busyAll ? (t('logging_out') || 'Logging out…') : (t('log_out_all_others') || 'Log out all other devices')}
            </button>
          )}
        </>
      )}
    </div>
  );
}
