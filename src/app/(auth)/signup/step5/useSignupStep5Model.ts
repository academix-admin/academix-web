'use client';

import { useCallback, useEffect, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useSignup, type Role } from '@/lib/stacks/signup-stack';
import { keptRole } from '../signup-rules';
import { browserSignupDeps, fetchRoles, type SignupDeps } from '../signup-service';

export type RolesState = 'loading' | 'data' | 'empty' | 'error';

/**
 * Step 5's view model (the starting role; the app's UserSignUpViewModel roles). Roles are earned,
 * not bought (Part VIII §3): fetch_roles returns only the roles a person can start with.
 */
export function useSignupStep5Model(deps: SignupDeps = browserSignupDeps) {
  const { lang } = useLanguage();
  const { signup, signup$, __meta } = useSignup();
  // 'roles_v2': the list under 'roles' was cached with every role and its buy-in.
  const [roles, demandRoles] = useDemandState<Role[]>([], {
    key: 'roles_v2', scope: 'signup_flow', persist: true, ttl: 3600, deps: [lang],
  });
  const [load, setLoad] = useState<RolesState>('loading');

  const loadRoles = useCallback(() => {
    demandRoles(async ({ set, get }) => {
      if (get().length === 0) setLoad('loading');
      const result = await fetchRoles(lang, deps);
      if (result.kind === 'data') set(result.items);
      else if (result.kind === 'failed' && result.error) console.error('roles', result.error);
      setLoad(result.kind === 'data' ? 'data' : result.kind === 'empty' ? 'empty' : 'error');
    });
  }, [lang, deps, demandRoles]);

  useEffect(() => {
    loadRoles();
  }, [loadRoles]);

  // Keep the saved role only while it is offered; a single role is chosen for the person.
  useEffect(() => {
    if (!__meta.isHydrated || roles.length === 0) return;
    const kept = keptRole(signup.role, roles);
    if (kept?.roles_id !== signup.role?.roles_id) signup$.setField({ field: 'role', value: kept });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [roles, signup.role, __meta.isHydrated]);

  return {
    needsStep1: !signup.fullName && __meta.isHydrated,
    roles,
    state: roles.length > 0 ? ('data' as const) : load,
    role: signup.role,
    chooseRole: (role: Role) => signup$.setField({ field: 'role', value: role }),
    retry: loadRoles,
    canContinue: Boolean(signup.role && roles.some((r) => r.roles_id === signup.role!.roles_id)),
    advance: () => signup$.setStep(6),
  };
}
