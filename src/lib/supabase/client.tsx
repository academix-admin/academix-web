import { createClient } from '@supabase/supabase-js';
import type { BackendSessionGateError } from '@academix-admin/domain-types';
import { fetchWithTimeout } from '@/utils/timeout';
import { reportRefusal } from '@/lib/report-error';
import { READ_TIMEOUT_MS, isReadRequest } from './read-request';

const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL!;
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!;

/**
 * Global session-gate interceptor.
 *
 * The Supabase db_pre_request (`public.enforce_session`) refuses a revoked or locked session with a
 * sentinel body — `{ code: 'AX_SESSION_REVOKED' }` (401) or `{ code: 'AX_APP_LOCKED' }` (423). We
 * detect it ONCE here and broadcast a window event so AuthProvider (sign out) and AppLock (re-lock)
 * can react — no per-call-site handling. Deleting the client overlay can't help: the request itself
 * already failed server-side. Only 401/423 responses are inspected, so normal traffic is untouched.
 *
 * Also handles the "returned after a long background" case: a plain 401 that ISN'T the gate sentinel
 * means the JWT/session was rejected (expired/invalid/refresh-token gone). We confirm via a refresh and,
 * if the session can't be revived, force re-auth — otherwise the app looked "logged in" while every
 * request 401'd and it never left for /login.
 */
const AX_GATE_EVENTS: Record<string, string> = {
  AX_SESSION_REVOKED: 'ax:session-revoked',
  AX_APP_LOCKED: 'ax:app-locked',
  // Session real, but no academix profile yet (mid-onboarding). Same event as AX_APP_LOCKED —
  // the accountExists flag computed below (not a separate body/header field, see gateBodyFrom's
  // note) tells AppLock not to raise the PIN overlay for this one.
  AX_APP_LOCKED_NO_ACCOUNT: 'ax:app-locked',
};

// Pull the AX gate sentinel out of a PostgREST error body as the single-source BackendSessionGateError
// contract. Depending on PostgREST version a RAISE'd JSON arrives either at the top level (`{ code, ... }`)
// or nested under `message` as a JSON string.
//
// NOTE: account_exists is encoded directly in `code` (AX_APP_LOCKED vs AX_APP_LOCKED_NO_ACCOUNT),
// not a separate body field or response header. Both were tried and don't work: PostgREST's `raise
// sqlstate 'PGRST'` convention only ever extracts code/message/details/hint from the raised message
// JSON onto the response body, silently dropping any other key (verified live) — and a custom
// response header doesn't reach a browser either, since PostgREST's Access-Control-Expose-Headers is
// a fixed built-in list a custom header can't join (verified live: curl sees it, a real browser
// fetch() cannot). code/message are the two fields PostgREST reliably delivers, so that's what
// carries the signal.
function gateBodyFrom(body: unknown): BackendSessionGateError | undefined {
  if (!body || typeof body !== 'object') return undefined;
  const b = body as Partial<BackendSessionGateError> & { message?: unknown };
  if (typeof b.code === 'string' && AX_GATE_EVENTS[b.code]) {
    return { code: b.code, message: typeof b.message === 'string' ? b.message : '' };
  }
  if (typeof b.message === 'string') {
    try {
      const inner = JSON.parse(b.message) as Partial<BackendSessionGateError>;
      if (typeof inner.code === 'string' && AX_GATE_EVENTS[inner.code]) {
        return { code: inner.code, message: inner.message ?? '' };
      }
    } catch { /* message isn't JSON */ }
  }
  return undefined;
}

// A non-sentinel 401 means our token was rejected. Confirm with an ACTUAL round-trip rather than
// checking the locally-cached session's expiry: this Supabase project issues effectively
// non-expiring JWTs (see AppLock's doc comment), so a session revoked SERVER-SIDE still looks
// locally "alive" forever — the old expires_at check could structurally never catch that case,
// which is why a genuinely-revoked session sometimes never triggered a redirect until a manual
// page refresh forced AuthProvider's own init check to run. session_touch is a lightweight
// authenticated RPC that no-ops if the session is fine and fails if it's been revoked/locked; if
// that failure carries a recognized AX_ gate code, gateFetch's own wrapping of this SAME call
// already dispatched the right event — only an unrecognized failure (network error, non-gate 401)
// falls through to the conservative "treat as revoked" default. Guarded so a burst of 401s
// triggers a single check.
/**
 * Probes the session with a lightweight authenticated RPC.
 *
 * Returns true when the session is usable OR when the answer is inconclusive — deliberately biased
 * that way, because the only action taken on false is signing the user out. A recognised AX_ gate
 * code counts as usable: the gate refused this request for a reason it already broadcast precisely
 * (locked / revoked). A thrown error means the round-trip never completed, which proves nothing
 * about the session.
 */
async function sessionLooksUsable(): Promise<boolean> {
  try {
    const { error } = await supabaseBrowser.rpc('session_touch');
    if (!error) return true;
    return String((error as { code?: string }).code ?? '').startsWith('AX_');
  } catch {
    return true;
  }
}

// A merely EXPIRED access token also produces a non-gate 401, and that is recoverable by a refresh —
// it is NOT a revoked session. Conflating the two signs people out for no reason (observed in the
// Flutter app on a cold start, where the first request 401'd while the client's own refresh was
// still in flight). Refresh first; only call it a revoke if the session still fails afterwards.
let sessionRecheckInFlight = false;
async function revokeIfSessionDead() {
  if (sessionRecheckInFlight) return;
  sessionRecheckInFlight = true;
  try {
    if (await sessionLooksUsable()) return;

    try {
      const { error } = await supabaseBrowser.auth.refreshSession();
      // A rejected refresh token is a real, unrecoverable dead session.
      if (error) {
        window.dispatchEvent(new CustomEvent(AX_GATE_EVENTS.AX_SESSION_REVOKED));
        return;
      }
    } catch {
      return; // network or unexpected shape — stay undecided
    }

    if (await sessionLooksUsable()) return;
    window.dispatchEvent(new CustomEvent(AX_GATE_EVENTS.AX_SESSION_REVOKED));
  } finally {
    sessionRecheckInFlight = false;
  }
}

/**
 * Park an app-locked request until the PIN clears the lock.
 *
 * `enforce_session` refuses EVERY request while locked, so an operation the user was in the middle
 * of — submitting a quiz answer, a transaction — failed outright the moment the idle window lapsed.
 * Entering the PIN repaired the session but not the already-failed call, so the user was left on a
 * broken screen with no way forward but to back out and start again. Holding the request until
 * `ax:app-unlocked` and re-issuing it once means the caller only ever sees a slower request.
 */
const PARK_TIMEOUT_MS = 45_000;
const MAX_PARKED = 8;
const LOCK_SETTLE_MS = 300;
let parked = 0;

/**
 * Only park when the PIN overlay is actually on screen, i.e. a human can still release it. AppLock
 * marks the document while locked. Without this check a request refused by a stale locked session —
 * with no overlay up, e.g. while signing in again — would hang until the caller's own timeout and
 * surface as a bogus "no internet" on a perfectly good connection.
 */
const isLockOverlayUp = () => document.documentElement.dataset.axLocked === '1';

function waitForUnlock(timeoutMs: number): Promise<boolean> {
  return new Promise((resolve) => {
    const cleanup = () => {
      window.clearTimeout(timer);
      window.removeEventListener('ax:app-unlocked', onUnlocked);
    };
    const onUnlocked = () => { cleanup(); resolve(true); };
    const timer = window.setTimeout(() => { cleanup(); resolve(false); }, timeoutMs);
    window.addEventListener('ax:app-unlocked', onUnlocked);
  });
}

// Only replay a request whose body can actually be sent twice. supabase-js sends JSON strings, so
// this covers real traffic; a ReadableStream upload is single-use and just gets the normal 423.
function isReplayable(input: RequestInfo | URL, init?: RequestInit): boolean {
  if (typeof input !== 'string' && !(input instanceof URL)) return false; // a Request may be consumed
  const b = init?.body;
  return (
    b == null ||
    typeof b === 'string' ||
    b instanceof URLSearchParams ||
    b instanceof Blob ||
    b instanceof ArrayBuffer ||
    ArrayBuffer.isView(b)
  );
}

// session_touch is a deliberate no-op while locked (it cannot unlock anything) and backs
// revokeIfSessionDead's recheck — parking it would stall the check meant to resolve the session.
function isGateRpc(input: RequestInfo | URL): boolean {
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : '';
  return url.includes('/rpc/session_touch') || url.includes('/rpc/session_unlock');
}

const gateFetch: typeof fetch = async (input, init) => {
  const res = await (isReadRequest(input, init) ? fetchWithTimeout(input, init, READ_TIMEOUT_MS) : fetch(input, init));
  reportRefusal(input, res);
  if ((res.status === 401 || res.status === 423) && typeof window !== 'undefined') {
    let handled = false;
    try {
      const gate = gateBodyFrom(await res.clone().json());
      if (gate) {
        const accountExists = gate.code === 'AX_APP_LOCKED';
        window.dispatchEvent(new CustomEvent(AX_GATE_EVENTS[gate.code], { detail: { accountExists } }));
        handled = true;

        const isLock = gate.code === 'AX_APP_LOCKED' || gate.code === 'AX_APP_LOCKED_NO_ACCOUNT';
        if (isLock && parked < MAX_PARKED && !isGateRpc(input) && isReplayable(input, init)) {
          parked++;
          try {
            // Give AppLock a moment to raise the overlay in response to the event above, then only
            // hold the request if it actually came up (see isLockOverlayUp).
            await new Promise((r) => setTimeout(r, LOCK_SETTLE_MS));
            if (isLockOverlayUp() && (await waitForUnlock(PARK_TIMEOUT_MS))) {
              return await fetch(input, init);
            }
          } catch {
            /* retry failed outright — fall through to the original 423 */
          } finally {
            parked--;
          }
        }
      }
    } catch {
      /* non-JSON body — fall through */
    }
    // Not the gate sentinel, but a 401 = token rejected. 423 without a sentinel is left alone (it's an
    // app-lock signal we don't recognise, not an auth failure).
    if (!handled && res.status === 401) void revokeIfSessionDead();
  }
  // _consent_01 (D15): an account under 18 waiting for a parent or guardian. GuardianGate listens and
  // shows the consent screen; the request itself is not retried.
  if (res.status === 403 && typeof window !== 'undefined') {
    try {
      const b = (await res.clone().json()) as { code?: string; message?: string };
      let code = b?.code;
      if (code !== 'AX_GUARDIAN_CONSENT' && typeof b?.message === 'string') {
        try { code = (JSON.parse(b.message) as { code?: string }).code; } catch { /* not JSON */ }
      }
      if (code === 'AX_GUARDIAN_CONSENT') window.dispatchEvent(new CustomEvent(GUARDIAN_CONSENT_EVENT));
    } catch { /* non-JSON body */ }
  }
  return res;
};

/** Fired when the server holds the account for a parent's or guardian's approval (D15). */
export const GUARDIAN_CONSENT_EVENT = 'ax:guardian-consent';

export const supabaseBrowser = createClient(supabaseUrl, supabaseAnonKey, {
  global: { fetch: gateFetch },
});
