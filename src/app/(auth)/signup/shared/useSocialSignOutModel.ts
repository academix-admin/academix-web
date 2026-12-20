'use client';

import { useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useSignup } from '@/lib/stacks/signup-stack';
import { hardLocalSignOut } from '@/utils/checkers';

/** What leaving a Google sign-up needs: drop the session, then forget the answers. */
export type SocialSignOutDeps = {
  signOut: () => Promise<void>;
  clearSignup: () => Promise<void>;
};

export const browserSocialSignOutDeps: SocialSignOutDeps = {
  signOut: hardLocalSignOut,
  // The answers and the in-memory password/PIN share the `signup_flow` scope.
  clearSignup: () => StateStack.core.clearScope('signup_flow'),
};

/**
 * A Google sign-up starts with a Google session but no profile, and AuthProvider sends that session
 * back to /signup from every entry page, so without this there was no way out of the steps (20 Dec).
 * Signing out drops the session first: with the answers cleared but the session kept, AuthProvider
 * would refill step 1 and bring the person straight back.
 */
export function useSocialSignOutModel(deps: SocialSignOutDeps = browserSocialSignOutDeps) {
  const { signup } = useSignup();
  const [busy, setBusy] = useState(false);
  const social = signup.provider != null && signup.provider !== '';

  /** Resolves true once signed out; the view then leaves for the Welcome page. */
  const signOut = async (): Promise<boolean> => {
    if (!social || busy) return false;
    setBusy(true);
    try {
      await deps.signOut();
      await deps.clearSignup();
      return true;
    } finally {
      setBusy(false);
    }
  };

  return { social, email: signup.email, busy, signOut };
}
