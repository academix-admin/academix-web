import { ensureSession } from '@/utils/checkers';
import { fetchWithTimeout } from '@/utils/timeout';
import { pinRefusal, type PinTrouble } from '../pin-management/pin-flow';

/**
 * The PIN's server calls (ACADEMIX_PLAN 5.5: no React here). The PIN is set and changed by the AWS
 * pin Lambda, which reads the caller from the JWT; the app's SecurityRepository calls the same.
 * A PIN is never stored on this side.
 */
const PIN_API = 'https://fz0b8vmhba.execute-api.eu-north-1.amazonaws.com/prod/pin';

/** Saved, or why not (`pin-flow` says what each one means for the page). */
export async function savePin(isNew: boolean, oldPin: string, newPin: string): Promise<'done' | PinTrouble> {
  try {
    const jwt = await ensureSession();
    if (!jwt) return { kind: 'session' };
    const res = await fetchWithTimeout(`${PIN_API}/${isNew ? 'new' : 'change'}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(isNew ? { userPin: newPin } : { oldPin, newPin }),
    }, 20000, 'Saving the PIN');
    if (res.ok) return 'done';
    return pinRefusal(res.status, await res.json().catch(() => null));
  } catch (error) {
    console.error('save PIN', error);
    return { kind: 'failed' };
  }
}

/** GoTrue's answers that mean "verify again" when setting a password (see password-management). */
export const REVERIFY_CODES = ['reauthentication_needed', 'current_password_required', 'current_password_invalid'];
