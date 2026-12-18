import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * Sign-up's server calls, with no React (pair E5, ACADEMIX_PLAN 5.5). Each returns a result the page
 * turns into the next step or a message; dependencies come in through `SignupDeps`, so
 * `signup-service.test.ts` runs them on fakes. Each step adds its own here.
 */

export type EmailCheck = { kind: 'free' } | { kind: 'taken' } | { kind: 'failed'; error?: unknown };

export interface SignupDeps {
  /** true when an account already has this email (`check_email_exist`). */
  emailExists(email: string): Promise<{ data: unknown; error: unknown }>;
}

export const browserSignupDeps: SignupDeps = {
  emailExists: async (email) => {
    const { data, error } = await supabaseBrowser.rpc('check_email_exist', { p_email: email });
    return { data, error };
  },
};

export async function checkEmail(email: string, deps: SignupDeps = browserSignupDeps): Promise<EmailCheck> {
  try {
    const { data, error } = await deps.emailExists(email.trim());
    if (error) return { kind: 'failed', error };
    return data === true ? { kind: 'taken' } : { kind: 'free' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}
