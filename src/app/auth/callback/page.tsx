'use client';

/**
 * OAuth landing route.
 *
 * Normally does nothing: Supabase parses the returned session and the app-wide AuthProvider resolves
 * the profile and routes (profile → /main, new social user → /signup), under the one AuthBlocker.
 *
 * When the sign-in is rejected server-side (the auth.sessions gate trigger raises — e.g. a blocked
 * region / disabled cohort for Google/OAuth), no session comes back and AuthProvider forwards this
 * route to /login. We drop a marker so /login re-checks the gate (via cf-ipcountry) and shows a clear
 * message — the raw reason doesn't survive GoTrue/supabase-js, so the login screen resolves it itself.
 */
import { useEffect } from 'react';

export default function AuthCallback() {
  useEffect(() => {
    // 'refused': the sign-in service itself said no (a person who closed Google's page comes back as access_denied).
    const said = new URLSearchParams(window.location.search).get('error') ?? new URLSearchParams(window.location.hash.slice(1)).get('error');
    try { sessionStorage.setItem('ax_auth_check', said && said !== 'access_denied' ? 'refused' : '1'); } catch { /* ignore */ }
  }, []);
  return null;
}
