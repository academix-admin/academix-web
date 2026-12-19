// The 6-digit PIN rule, server side (ACADEMIX_PLAN 5.5). The same rule as academix-web's
// utils/pin-rules.ts and the app's AcademixPinRules: 6 digits, and not guessable (one digit
// repeated, a run up or down, or a short block repeated). node --test pin-rules.test.mjs

export const PIN_LENGTH = 6;

export function isGuessablePin(pin) {
  const digits = pin.split('').map(Number);
  const steps = digits.slice(1).map((d, i) => d - digits[i]);
  if (steps.every((s) => s === 0)) return true;
  if (steps.every((s) => s === 1) || steps.every((s) => s === -1)) return true;
  for (const size of [2, 3]) {
    if (pin.length % size === 0 && pin === pin.slice(0, size).repeat(pin.length / size)) return true;
  }
  return false;
}

/** null for a good PIN; otherwise "PIN_FORMAT" (not 6 digits) or "PIN_WEAK" (guessable). */
export function pinProblem(pin) {
  if (!new RegExp(`^\\d{${PIN_LENGTH}}$`).test(pin)) return 'PIN_FORMAT';
  return isGuessablePin(pin) ? 'PIN_WEAK' : null;
}
