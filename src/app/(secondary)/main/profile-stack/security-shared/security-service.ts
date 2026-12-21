import { ensureSession } from '@/utils/checkers';

/**
 * The PIN's server calls (ACADEMIX_PLAN 5.5: no React here). The PIN is set and changed by the AWS
 * pin Lambda, which reads the caller from the JWT; the app's SecurityRepository calls the same.
 * A PIN is never stored on this side.
 */
const PIN_API = 'https://fz0b8vmhba.execute-api.eu-north-1.amazonaws.com/prod/pin';

export type SavePinResult = { kind: 'done' } | { kind: 'noSession' } | { kind: 'refused'; message?: string } | { kind: 'failed'; error?: unknown };

export async function savePin(isNew: boolean, oldPin: string, newPin: string): Promise<SavePinResult> {
  try {
    const jwt = await ensureSession();
    if (!jwt) return { kind: 'noSession' };
    const res = await fetch(`${PIN_API}/${isNew ? 'new' : 'change'}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(isNew ? { userPin: newPin } : { oldPin, newPin }),
    });
    if (res.ok) return { kind: 'done' };
    const body = await res.json().catch(() => ({}));
    return { kind: 'refused', message: typeof body?.error === 'string' ? body.error : undefined };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** GoTrue's answers that mean "verify again" when setting a password (see password-management). */
export const REVERIFY_CODES = ['reauthentication_needed', 'current_password_required', 'current_password_invalid'];
