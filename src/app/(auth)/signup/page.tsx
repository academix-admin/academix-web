'use client';

import KeyboardSafeFrame from '@/components/KeyboardSafeFrame/KeyboardSafeFrame';
import { useCallback, useEffect, useRef } from 'react';
import { useRouter } from 'next/navigation';
import { StateStack } from '@academix-admin/state-stack';
import NavigationStack from "@academix-admin/navigation-stack";
import SignUpStep1 from './step1/step1';
import SignUpStep2 from './step2/step2';
import SignUpStep3 from './step3/step3';
import SignUpStep4 from './step4/step4';
import SignUpStep5 from './step5/step5';
import SignUpStep6 from './step6/step6';
import SignUpStep7 from './step7/step7';
import Verification from './verification/verification';
import Otp from '../shared/otp/otp';
import { useShareInvite } from '@/lib/stacks/share-stack';

export default function SignUp() {
  const routes = {
    step1: SignUpStep1,
    step2: SignUpStep2,
    step3: SignUpStep3,
    step4: SignUpStep4,
    step5: SignUpStep5,
    step6: SignUpStep6,
    step7: SignUpStep7,
    verification: Verification,
    otp: Otp
  };
  /**
   * Clear the signup scope whenever the flow is LEFT, however that happens.
   *
   * It used to be cleared only in step1's cancelSignUp() and on the two success paths, so
   * abandoning signup with browser Back, swipe-back, or by navigating away left `signup_flow`
   * populated — and the next signup attempt started with the previous one's answers.
   *
   * Bound at the STACK level, not to a page: step1's onExit fires when advancing to step2, which
   * would wipe the scope mid-flow. `onExitStack` fires when the stack empties (popped past its
   * root), and the unmount cleanup covers leaving the /signup route outright. Both are idempotent,
   * and the success paths already clear it, so double-clearing is harmless.
   *
   * See ACADEMIX_PLAN §3b: flow-scoped state belongs on the navigation lifecycle, never in a
   * single click handler that other exit paths skip.
   */
  const clearSignupScope = useCallback(() => {
    StateStack.core.clearScope('signup_flow');
  }, []);

  /*
   * Cleared on a REAL unmount only. React StrictMode (dev) mounts, unmounts and mounts again at once;
   * a plain cleanup cleared the scope in that gap, wiping the answers AuthProvider had just prefilled
   * for a Google sign-up, so dev showed an empty step 1 instead of step 2 (20 Dec). The clear waits a
   * microtask and is skipped when the page is mounted again by then.
   */
  const mounted = useRef(false);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      queueMicrotask(() => {
        if (!mounted.current) clearSignupScope();
      });
    };
  }, [clearSignupScope]);

  /*
   * Popping step 1 (its back arrow) empties the stack. navigation-stack then calls `onExitStack`
   * INSTEAD of leaving the page itself (history.back()), so a handler that only cleaned up left an
   * empty stack on /signup: a white page (20 Dec). It now leaves as the library would have: back to
   * where the person came from, or the Welcome page when sign-up was opened directly.
   */
  const router = useRouter();

  /*
   * An invite link (/signup?invite=<username>, from a friend's Friends section) starts step 6 with that
   * friend filled in, removable, the same way a friend's shared quiz does.
   */
  const { invite, setInvite } = useShareInvite();
  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    const u = (q.get('invite') ?? q.get('ref'))?.replace(/^@/, '').trim();
    if (!u || !/^[a-z0-9._]{3,30}$/i.test(u) || invite?.username?.toLowerCase() === u.toLowerCase()) return;
    setInvite({ username: u, names: '', title: '', dismissed: false });
  }, [invite?.username, setInvite]);
  const exitSignup = useCallback(() => {
    clearSignupScope();
    if (window.history.length > 1) window.history.back();
    else router.replace('/welcome');
  }, [clearSignupScope, router]);

  return (
    <KeyboardSafeFrame>
      <NavigationStack
        id="signup"
        navLink={routes}
        entry="step1"
        transition="slide"
        persist={true}
        syncHistory={true}
        onExitStack={exitSignup}
      />
    </KeyboardSafeFrame>
  );
}
