'use client';

import { useEffect, useRef, useState } from 'react';
import { useSignup } from '@/lib/stacks/signup-stack';
import { useShareInvite } from '@/lib/stacks/share-stack';
import { inviterFormat } from '../signup-rules';
import { browserSignupDeps, findReferral, type SignupDeps } from '../signup-service';

export type InviterState = 'initial' | 'invalid' | 'self' | 'checking' | 'found' | 'notFound' | 'failed';

const LOOK_UP_AFTER_MS = 500;

/**
 * Step 6's view model (who invited you; the app's UserSignUpViewModel typeInviter). Optional. The
 * friend is looked up half a second after the last key, and only the latest answer counts (as the
 * username in step 3).
 */
export function useSignupStep6Model(deps: SignupDeps = browserSignupDeps) {
  const { signup, signup$, __meta } = useSignup();
  const [text, setText] = useState(() => signup.referral?.users_username.replace('@', '') ?? '');
  const [state, setState] = useState<InviterState>(() => (signup.referral ? 'found' : 'initial'));
  const latest = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const { invite, setInvite } = useShareInvite();

  // Came from a friend's shared quiz: start with that friend, looked up like a typed name. Once.
  const tried = useRef(false);
  useEffect(() => {
    if (tried.current || !invite || invite.dismissed || signup.referral || !signup.username) return;
    if (invite.username.toLowerCase() === signup.username.replace('@', '').toLowerCase()) return;
    tried.current = true;
    const ask = ++latest.current;
    setText(invite.username);
    setState('checking');
    void findReferral(invite.username, deps).then((result) => {
      if (ask !== latest.current) return;
      if (result.kind === 'found') {
        signup$.setField({ field: 'referral', value: result.referral });
        setState('found');
      } else {
        setText('');
        setState('initial');
      }
    });
  }, [invite, signup.referral, signup.username, signup$, deps]);

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current);
  }, []);

  const type = (raw: string) => {
    const value = raw.replace('@', '').trim();
    setText(value);
    if (signup.referral) signup$.setField({ field: 'referral', value: null });
    if (timer.current) clearTimeout(timer.current);
    const format = inviterFormat(value, signup.username);
    if (format !== 'ok') {
      latest.current += 1;
      setState(format);
      return;
    }
    const ask = ++latest.current;
    setState('checking');
    timer.current = setTimeout(async () => {
      const result = await findReferral(value, deps);
      if (ask !== latest.current) return; // a newer name was typed
      if (result.kind === 'found') signup$.setField({ field: 'referral', value: result.referral });
      else if (result.kind === 'failed' && result.error) console.error('referral', result.error);
      setState(result.kind);
    }, LOOK_UP_AFTER_MS);
  };

  const remove = () => {
    latest.current += 1;
    setText('');
    setState('initial');
    if (invite && signup.referral && invite.username.toLowerCase() === signup.referral.users_username.replace('@', '').toLowerCase()) {
      setInvite({ ...invite, dismissed: true });
    }
    signup$.setField({ field: 'referral', value: null });
  };

  return {
    needsStep1: !signup.fullName && __meta.isHydrated,
    text,
    state,
    referral: signup.referral,
    /** The shared quiz this friend came from, when step 6 filled them in from it. */
    fromQuiz: invite && signup.referral && invite.username.toLowerCase() === signup.referral.users_username.replace('@', '').toLowerCase() ? invite.title : null,
    type,
    remove,
    /** Optional: an empty field skips; anything typed must be found first. */
    canContinue: state === 'initial' || state === 'found',
    advance: () => signup$.setStep(7),
  };
}
