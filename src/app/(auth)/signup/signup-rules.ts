/**
 * Sign-up's rules, with no React and no network (pair E5, ACADEMIX_PLAN 5.5). Each step adds its own
 * here; `signup-rules.test.ts` covers them. The app's UserSignUpViewModel has the same rules.
 */

export const SIGNUP_STEPS = 7;

/** A full name is 4 or more characters once trimmed (surname first, then other names). */
export function nameState(name: string): 'initial' | 'short' | 'valid' {
  const trimmed = name.trim();
  if (trimmed.length === 0) return 'initial';
  return trimmed.length > 3 ? 'valid' : 'short';
}

export function isSignupEmail(value: string): boolean {
  return /^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/.test(value.trim());
}

/** Shown only once something is typed: nothing yet, a valid email, or not one. */
export function emailState(value: string): 'initial' | 'invalid' | 'valid' {
  if (value.trim().length === 0) return 'initial';
  return isSignupEmail(value) ? 'valid' : 'invalid';
}

/**
 * Step 2's picker search: items with any of their texts containing the query, any case. An empty query
 * keeps all. A country is found by its name, phone code or ISO code; a language by its name or code
 * (the app's countryMatches / languageMatches).
 */
export function filterByText<T>(items: T[], query: string, texts: (item: T) => string[]): T[] {
  const q = query.trim().toLowerCase();
  if (!q) return items;
  return items.filter((item) => texts(item).some((text) => text.toLowerCase().includes(q)));
}
