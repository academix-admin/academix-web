import { PIN_LENGTH, isGuessablePin } from '@/utils/pin-rules';

/**
 * Setting a PIN, one question at a time (owner, 27 Dec 2026): the PIN you use now, a new one, the new one again. No React and
 * nothing kept: the page holds this in memory only. A forgotten PIN skips the first question; withdrawals then wait 24 hours
 * (_pin_01_reset). The app's `pin_flow.dart` is the same.
 */
export type PinAsk = 'current' | 'new' | 'again' | 'done';
export type PinTrouble =
  | { kind: 'weak' | 'same' | 'differ' | 'exists' | 'session' | 'failed' | 'code' }
  | { kind: 'wrong'; left: number }
  | { kind: 'locked'; until: string };
export type PinFlow = { isNew: boolean; forgot: boolean; at: PinAsk; current: string; next: string; typed: string; trouble: PinTrouble | null; /** When withdrawals open again, after a reset. */ hold: string | null };

export const startPin = (isNew: boolean): PinFlow => ({ isNew, forgot: false, at: isNew ? 'new' : 'current', current: '', next: '', typed: '', trouble: null, hold: null });
export const forgotPin = (): PinFlow => ({ ...startPin(false), forgot: true, at: 'new' });
export const pinAsks = (f: PinFlow): PinAsk[] => (f.isNew || f.forgot ? ['new', 'again'] : ['current', 'new', 'again']);
const ask = (f: PinFlow, at: PinAsk, trouble: PinTrouble | null = null): PinFlow => ({ ...f, at, typed: '', trouble });

/** A digit more or less; the sixth moves on by itself. `save` when the server can be asked. */
export function typePin(f: PinFlow, typed: string): { flow: PinFlow; save: boolean } {
  if (typed.length < PIN_LENGTH) return { flow: { ...f, typed, trouble: null }, save: false };
  if (f.at === 'current') {
    // Asked again after a wrong one: the new PIN is already chosen, so there is nothing more to ask.
    if (f.next === typed) return { flow: { ...ask(f, 'new', { kind: 'same' }), current: typed, next: '' }, save: false };
    const flow = { ...f, current: typed, typed, trouble: null };
    return f.next ? { flow, save: true } : { flow: ask(flow, 'new'), save: false };
  }
  if (f.at === 'new') {
    if (isGuessablePin(typed)) return { flow: ask(f, 'new', { kind: 'weak' }), save: false };
    if (!f.isNew && typed === f.current) return { flow: ask(f, 'new', { kind: 'same' }), save: false };
    return { flow: { ...ask(f, 'again'), next: typed }, save: false };
  }
  if (typed !== f.next) return { flow: ask(f, 'again', { kind: 'differ' }), save: false };
  return { flow: { ...f, typed, trouble: null }, save: true };
}

export const savedPin = (f: PinFlow, hold: string | null = null): PinFlow => ({ ...ask(f, 'done'), current: '', next: '', hold });
export const anotherPin = (f: PinFlow): PinFlow => ({ ...ask(f, 'new'), next: '' });

/** The server said no: back to the question that is wrong, keeping the answers that are right. */
export function refusedPin(f: PinFlow, trouble: PinTrouble): PinFlow {
  switch (trouble.kind) {
    case 'wrong': case 'locked': return { ...ask(f, 'current', trouble), current: '' };
    case 'exists': return { ...ask(f, 'current', trouble), isNew: false };
    case 'weak': case 'same': return { ...ask(f, 'new', trouble), next: '' };
    default: return { ...f, at: 'again', typed: f.next, trouble }; // nothing was wrong with the PINs: Try again sends them as they are
  }
}

/** One question back; null leaves the page. */
export function backPin(f: PinFlow): PinFlow | null {
  if (f.at === 'again') return anotherPin(f);
  if (f.at === 'new' && f.forgot) return startPin(false);
  if (f.at === 'new' && !f.isNew) return { ...ask(f, 'current'), current: '', next: '' };
  return null;
}

/**
 * The PIN service itself answered, whatever the status: it always says `success`. A wrong PIN is a 401 and a locked one a 403, the same
 * numbers the gateway in front of it uses for a sign-in it does not know yet. Only that second kind may be sent again: asking a wrong
 * PIN again by itself used up all five tries at once (31 Dec 2026).
 */
export const pinAnswered = (body: unknown): boolean => typeof (body as { success?: unknown } | null)?.success === 'boolean';

/** What the PIN service's refusal means. It answers in JSON or, for a few, in plain words. */
export function pinRefusal(status: number, body: unknown): PinTrouble {
  const b = (body && typeof body === 'object' ? body : {}) as { code?: string; attempts_left?: number; locked_until?: string | null };
  if (b.locked_until) return { kind: 'locked', until: b.locked_until };
  if (typeof b.attempts_left === 'number') return { kind: 'wrong', left: b.attempts_left };
  if (b.code === 'PIN_WEAK' || b.code === 'PIN_FORMAT') return { kind: 'weak' };
  if (b.code === 'PIN_NEEDS_CODE') return { kind: 'code' };
  if (b.code === 'PIN_EXISTS') return { kind: 'exists' };
  return { kind: status === 401 || status === 403 ? 'session' : 'failed' };
}
