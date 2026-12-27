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
  const said = await send(isNew ? 'new' : 'change', isNew ? { userPin: newPin } : { oldPin, newPin });
  return 'kind' in said ? said : 'done';
}

/** A forgotten PIN (_pin_01_reset): no old one is sent, because the server asks for a code typed in the last 10 minutes. Withdrawals wait until `hold`. */
export async function resetPin(newPin: string): Promise<{ hold: string | null } | PinTrouble> {
  const said = await send('change', { reset: true, newPin });
  return 'kind' in said ? said : { hold: said.body?.withdraw_hold_until ?? null };
}

type Saved = { body: { withdraw_hold_until?: string | null } | null };
async function send(path: 'new' | 'change', body: object): Promise<Saved | PinTrouble> {
  try {
    const jwt = await ensureSession();
    if (!jwt) return { kind: 'session' };
    const res = await fetchWithTimeout(`${PIN_API}/${path}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    }, 20000, 'Saving the PIN');
    const answer = await res.json().catch(() => null);
    return res.ok ? { body: answer } : pinRefusal(res.status, answer);
  } catch (error) {
    console.error('save PIN', error);
    return { kind: 'failed' };
  }
}

/** GoTrue's answers that mean "verify again" when setting a password (see password-management). */
export const REVERIFY_CODES = ['reauthentication_needed', 'current_password_required', 'current_password_invalid'];
