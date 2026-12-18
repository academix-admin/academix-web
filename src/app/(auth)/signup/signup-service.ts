import { supabaseBrowser } from '@/lib/supabase/client';
import type { Country, Language } from '@/lib/stacks/signup-stack';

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
};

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

export async function checkEmail(email: string, deps: SignupDeps = browserSignupDeps): Promise<EmailCheck> {
  try {
    const { data, error } = await deps.emailExists(email.trim());
    if (error) return { kind: 'failed', error };
    return data === true ? { kind: 'taken' } : { kind: 'free' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}
