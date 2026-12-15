'use client';

import { useEffect, useState, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './step5.module.css';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useSignup, Role } from '@/lib/stacks/signup-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { useNav } from "@academix-admin/navigation-stack";
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { Header } from '@academix-admin/header';
import { displayRoleName } from '@/utils/roleLadder';

// Roles are earned, not bought (ACADEMIX_PLAN Part VIII §3). fetch_roles returns only the roles a
// person can start with (today: student), so this step shows them with no price and explains how
// the others are reached. The buy-in version is in _unused/academix-web/signup-step5-buy-in/.

interface RoleItemProps {
  onClick: () => void;
  role: Role;
  selected: boolean;
}

const RoleItem = ({ onClick, role, selected }: RoleItemProps) => {
  const { applyTheme } = useTheme();
  const { t, lang } = useLanguage();

  return (
    <div
      onClick={onClick}
      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onClick(); } }}
      className={`
        ${styles.roleCard}
        ${selected ? styles.roleCardSelected : `${applyTheme(styles, 'roleCardUnselected')}`}
        ${applyTheme(styles, 'roleCard')}
      `}
      role="button"
      tabIndex={0}
      aria-pressed={selected}
    >
      <div className={styles.radioCircle}>
        {selected && <div className={styles.radioDot} />}
      </div>
      <div className={styles.roleInfo}>
        <span className={styles.roleTitle}>{displayRoleName(role.roles_identity, lang)}</span>
        <span className={styles.roleTier}>{t('roles_signup_base')}</span>
      </div>
    </div>
  );
};


export default function SignUpStep5() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const { signup, signup$, __meta } = useSignup();
  const nav = useNav();
  const isTop = nav.isTop();

  // 'roles_v2': the list under 'roles' was cached with every role and its buy-in.
  const [roles, demandRoles] = useDemandState<Role[]>([], {
    key: 'roles_v2',
    scope: 'signup_flow',
    persist: true,
    ttl: 3600,
    deps: [lang],
  });

  const [firstname, setFirstname] = useState('');
  const [canGoBack, setCanGoBack] = useState(false);
  const [continueLoading, setContinueLoading] = useState(false);
  const [roleState, setRoleState] = useState('initial');

  useEffect(() => {
    if (!signup.fullName && __meta.isHydrated && isTop) { nav.go('step1'); }
    setFirstname(capitalize(getLastNameOrSingle(signup.fullName)));
  }, [signup.fullName, __meta.isHydrated, isTop]);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
    loadRoles();
  }, []);

  useEffect(() => {
    if (roles.length <= 0 && roleState === 'data') setRoleState("empty");
  }, [roles]);

  // A role saved earlier in this sign-up may no longer be offered (the server refuses it at the
  // end). Keep the saved one only if it is still in the list; with a single role, pick it.
  useEffect(() => {
    if (!__meta.isHydrated || roles.length === 0) return;
    const stillOffered = signup.role && roles.some(r => r.roles_id === signup.role!.roles_id);
    if (stillOffered) return;
    signup$.setField({ field: 'role', value: roles.length === 1 ? roles[0] : null });
  }, [roles, signup.role, __meta.isHydrated]);

  const loadRoles = useCallback(() => {
    demandRoles(async ({ set, get }) => {
      const check = get().length;
      if (!check || check === 0) setRoleState("loading");
      try {
        const { data, error } = await supabaseBrowser.rpc('fetch_roles', { p_locale: lang });
        if (error) throw error;
        if (data.length > 0) {
          set(data || []);
          setRoleState("data");
        } else {
          setRoleState("empty");
        }
      } catch (err) {
        setRoleState("error");
        console.error('Failed to fetch roles:', err);
      }
    });
  }, [lang]);

  const handleRole = (role: Role) => {
    signup$.setField({ field: 'role', value: role });
  };

  const isFormValid = !!signup.role && roles.some(r => r.roles_id === signup.role!.roles_id);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!isFormValid) return;
    setContinueLoading(true);
    signup$.setStep(6);
    nav.push('step6');
    setContinueLoading(false);
  };

  return (
    <main className={`${applyTheme(styles, 'container')}`}>
      {continueLoading && <div className={styles.continueLoadingOverlay} aria-hidden="true" />}

      <Header
        title={t('sign_up')}
        theme={theme}
        showBack={canGoBack}
        onBack={() => nav.pop()}
        backDisabled={continueLoading}
        rightContent={(
          <Link className={styles.logoContainer} href="/">
            <Image
              className={styles.logo}
              src="/assets/image/academix-logo.png"
              alt="Academix Logo"
              width={40}
              height={40}
              priority
            />
          </Link>
        )}
      />

      <div className={styles.innerBody}>
        <CachedLottie
          id="signup-step5"
          src="/assets/lottie/sign_up_step_5_lottie_1.json"
          className={styles.welcome_wrapper}
          restoreProgress
        />

        <h2 className={styles.stepTitle}>{t('hi_name', { name: firstname })}</h2>
        <p className={styles.stepSubtitle}>{t('step_x_of_y', { current: 5, total: 7 })}</p>

        <div className={styles.form}>
          <div className={styles.formGroup}>
            <label htmlFor="role" className={styles.label}>
              {t('choose_role')}
            </label>
            <div className={styles.roleState}>
              {roleState === 'loading' && roles.length <= 0 && (<LoadingView text={t('loading')} />)}
              {roleState === 'empty' && roles.length <= 0 && (<NoResultsView text="No results found." buttonText="Try Again" onButtonClick={loadRoles} />)}
              {roleState === 'error' && roles.length <= 0 && (<ErrorView text="Error occurred." buttonText="Try Again" onButtonClick={loadRoles} />)}
            </div>
            {roles.length > 0 && (
              <div className={styles.rolesGrid}>
                {[...roles].reverse().map((role) => (
                  <RoleItem
                    key={role.roles_id}
                    onClick={() => handleRole(role)}
                    role={role}
                    selected={signup.role?.roles_id === role.roles_id}
                  />
                ))}
              </div>
            )}
            {roles.length > 0 && (
              <p className={styles.earnedNote}>{t('roles_earned_note')}</p>
            )}
          </div>

          <button
            type="submit"
            className={styles.continueButton}
            disabled={!isFormValid || continueLoading}
            aria-disabled={!isFormValid || continueLoading}
            onClick={handleSubmit}
          >
            {continueLoading ? <span className={styles.spinner}></span> : t('continue')}
          </button>
        </div>
      </div>
    </main>
  );
}
