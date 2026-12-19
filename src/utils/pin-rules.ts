/**
 * The 6-digit PIN rules, once (ACADEMIX_PLAN 5.5). The PIN unlocks the app (the idle lock) and
 * confirms important actions, so a PIN anyone could guess is refused. Every screen that sets a PIN
 * uses these; the app's AcademixPinRules is the same.
 *
 * Like passwords, a PIN is never written to a persisted state-stack.
 */
export const PIN_LENGTH = 6;

/** empty: nothing typed; incomplete: fewer than 6; invalid: not only digits; weak: guessable. */
export type PinState = 'empty' | 'incomplete' | 'invalid' | 'weak' | 'ok';

/**
 * Guessable: one digit repeated (111111), a run up or down (123456, 987654), or a short block
 * repeated (121212, 123123).
 */
export function isGuessablePin(pin: string): boolean {
  const digits = pin.split('').map(Number);
  const steps = digits.slice(1).map((d, i) => d - digits[i]);
  if (steps.every((s) => s === 0)) return true;
  if (steps.every((s) => s === 1) || steps.every((s) => s === -1)) return true;
  for (const size of [2, 3]) {
    if (pin.length % size === 0 && pin === pin.slice(0, size).repeat(pin.length / size)) return true;
  }
  return false;
}

export function pinState(pin: string): PinState {
  if (pin.length === 0) return 'empty';
  if (!/^\d+$/.test(pin)) return 'invalid';
  if (pin.length < PIN_LENGTH) return 'incomplete';
  if (pin.length > PIN_LENGTH) return 'invalid';
  return isGuessablePin(pin) ? 'weak' : 'ok';
}
