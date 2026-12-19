import { supabaseBrowser } from '@/lib/supabase/client';
import type { Country, Language, Referral, Role, UserRegistrationData } from '@/lib/stacks/signup-stack';
import { ensureSession, fetchUserData } from '@/utils/checkers';
import type { UserData } from '@/models/user-data';
import type { ProfilePayload } from './signup-rules';

/**
 * Sign-up's server calls, with no React (pair E5, ACADEMIX_PLAN 5.5). Each returns a result the page
 * turns into the next step or a message; dependencies come in through `SignupDeps`, so
 * `signup-service.test.ts` runs them on fakes. Each step adds its own here.
 */

export type EmailCheck = { kind: 'free' } | { kind: 'taken' } | { kind: 'failed'; error?: unknown };

/** A list for a picker: its items, nothing to show, or a failure. */
export type ListResult<T> = { kind: 'data'; items: T[] } | { kind: 'empty' } | { kind: 'failed'; error?: unknown };

export interface SignupDeps {
  /** true when an account already has this email (`check_email_exist`). */
  emailExists(email: string): Promise<{ data: unknown; error: unknown }>;
  /** The countries sign-up offers, named in `locale` (`fetch_country`). */
  countries(locale: string): Promise<{ data: unknown; error: unknown }>;
  /** The languages sign-up offers, named in `locale` (`fetch_languages`). */
  languages(locale: string): Promise<{ data: unknown; error: unknown }>;
  /** The roles a person can start with, named in `locale` (`fetch_roles`; today: student). */
  roles(locale: string): Promise<{ data: unknown; error: unknown }>;
  /** true when the username (with its @) is taken (`check_username_exist`). */
  usernameExists(username: string): Promise<{ data: unknown; error: unknown }>;
  /** The person with this username (with its @), or null (`get_referral_data`). */
  referral(username: string): Promise<{ data: unknown; error: unknown }>;
  /** true when the full phone number (with its country code) is taken (`check_phone_exist`). */
  phoneExists(phone: string): Promise<{ data: unknown; error: unknown }>;
}

export const browserSignupDeps: SignupDeps = {
  emailExists: async (email) => {
    const { data, error } = await supabaseBrowser.rpc('check_email_exist', { p_email: email });
    return { data, error };
  },
  countries: async (locale) => {
    const { data, error } = await supabaseBrowser.rpc('fetch_country', { p_locale: locale });
    return { data, error };
  },
  languages: async (locale) => {
    const { data, error } = await supabaseBrowser.rpc('fetch_languages', { p_locale: locale });
    return { data, error };
  },
  roles: async (locale) => {
    const { data, error } = await supabaseBrowser.rpc('fetch_roles', { p_locale: locale });
    return { data, error };
  },
  usernameExists: async (username) => {
    const { data, error } = await supabaseBrowser.rpc('check_username_exist', { p_username: username });
    return { data, error };
  },
  referral: async (username) => {
    const { data, error } = await supabaseBrowser.rpc('get_referral_data', { p_username: username });
    return { data, error };
  },
  phoneExists: async (phone) => {
    const { data, error } = await supabaseBrowser.rpc('check_phone_exist', { p_phone: phone });
    return { data, error };
  },
};

/** Free, taken, or the check failed. */
export type Availability = { kind: 'free' } | { kind: 'taken' } | { kind: 'failed'; error?: unknown };

async function availability(ask: () => Promise<{ data: unknown; error: unknown }>): Promise<Availability> {
  try {
    const { data, error } = await ask();
    if (error) return { kind: 'failed', error };
    return data === true ? { kind: 'taken' } : { kind: 'free' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** Step 3: is `@username` free? (Pass the name without the @.) */
export const checkUsername = (username: string, deps: SignupDeps = browserSignupDeps) =>
  availability(() => deps.usernameExists(`@${username}`));

/** Step 3: is the full number (country code + digits) free? */
export const checkPhone = (phone: string, deps: SignupDeps = browserSignupDeps) =>
  availability(() => deps.phoneExists(phone));

async function list<T>(load: () => Promise<{ data: unknown; error: unknown }>): Promise<ListResult<T>> {
  try {
    const { data, error } = await load();
    if (error) return { kind: 'failed', error };
    const items = Array.isArray(data) ? (data as T[]) : [];
    return items.length > 0 ? { kind: 'data', items } : { kind: 'empty' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

export const fetchCountries = (locale: string, deps: SignupDeps = browserSignupDeps) =>
  list<Country>(() => deps.countries(locale));

export const fetchLanguages = (locale: string, deps: SignupDeps = browserSignupDeps) =>
  list<Language>(() => deps.languages(locale));

/** Step 5: the roles a person can start with (roles are earned, not bought: Part VIII §3). */
export const fetchRoles = (locale: string, deps: SignupDeps = browserSignupDeps) => list<Role>(() => deps.roles(locale));

export async function checkEmail(email: string, deps: SignupDeps = browserSignupDeps): Promise<EmailCheck> {
  try {
    const { data, error } = await deps.emailExists(email.trim());
    if (error) return { kind: 'failed', error };
    return data === true ? { kind: 'taken' } : { kind: 'free' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

export type ReferralResult = { kind: 'found'; referral: Referral } | { kind: 'notFound' } | { kind: 'failed'; error?: unknown };

/** Step 6: the friend who invited you, by username (pass it without the @). */
export async function findReferral(username: string, deps: SignupDeps = browserSignupDeps): Promise<ReferralResult> {
  try {
    const { data, error } = await deps.referral(`@${username}`);
    if (error) return { kind: 'failed', error };
    const found = data as Referral | null;
    return found && found.users_id ? { kind: 'found', referral: found } : { kind: 'notFound' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** Creating the account: the calls step 7 (Google) and verification (email) make. */
export interface AccountDeps {
  /** The signed-in session's access token, refreshed when needed, or null. */
  sessionToken(): Promise<string | null>;
  /** Creates the profile for an existing Google auth user (`/api/create-oauth-user`). */
  createOAuthProfile(payload: ProfilePayload, token: string): Promise<{ ok: boolean; body: unknown }>;
  /** The created user, as the app holds it (`fetchUserData`). */
  loadUser(authUserId: string, locale: string): Promise<UserData | null>;
  /** Creates an email or phone account and sends its code (`/api/create-user`). */
  createAccount(data: UserRegistrationData): Promise<{ ok: boolean; body: unknown }>;
}

export const browserAccountDeps: AccountDeps = {
  sessionToken: ensureSession,
  createOAuthProfile: async (payload, token) => {
    const res = await fetch('/api/create-oauth-user', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify(payload),
    });
    return { ok: res.ok, body: await res.json().catch(() => ({})) };
  },
  loadUser: fetchUserData,
  createAccount: async (data) => {
    const res = await fetch('/api/create-user', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(data),
    });
    return { ok: res.ok, body: await res.json().catch(() => ({})) };
  },
};

export type AccountResult = { kind: 'created'; user: UserData } | { kind: 'failed'; message?: string; error?: unknown };

/**
 * Step 7 for a Google sign-up: the auth user exists already (Google verified the email), so the
 * profile is created straight away, with no password and no code. A retry after a profile was made
 * (`PROFILE_EXISTS`) counts as created.
 */
export async function createOAuthAccount(
  payload: ProfilePayload,
  authUserId: string,
  locale: string,
  deps: AccountDeps = browserAccountDeps,
): Promise<AccountResult> {
  try {
    const token = await deps.sessionToken();
    if (!token) return { kind: 'failed' };
    const { ok, body } = await deps.createOAuthProfile(payload, token);
    const result = (body ?? {}) as { success?: boolean; code?: string; message?: string };
    if ((!ok || result.success === false) && result.code !== 'PROFILE_EXISTS') {
      return { kind: 'failed', message: result.message };
    }
    const user = await deps.loadUser(authUserId, locale);
    return user ? { kind: 'created', user } : { kind: 'failed' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

export type CodeResult = { kind: 'sent' } | { kind: 'failed'; message?: string; error?: unknown };

/**
 * Verification, for an email or phone sign-up: creates the account and sends the code. A success is
 * `success: true`, with or without the new user's record: under D14 the server answers an address that
 * already has an account exactly as a new one (and tells its owner instead), so there may be no
 * record to return. The user is loaded after the code is entered.
 */
export async function sendSignupCode(data: UserRegistrationData, deps: AccountDeps = browserAccountDeps): Promise<CodeResult> {
  try {
    const { ok, body } = await deps.createAccount(data);
    const result = (body ?? {}) as { success?: boolean; user?: unknown; message?: string };
    if (ok && (result.success === true || result.user)) return { kind: 'sent' };
    return { kind: 'failed', message: result.message };
  } catch (error) {
    return { kind: 'failed', error };
  }
}
