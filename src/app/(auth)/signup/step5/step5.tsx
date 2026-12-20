'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { RadioGroup } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthChoiceLabel, AuthHeading, AuthStepProgress, authChoiceClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { RoleLadderPanel } from '@/components/IntroPanels/IntroPanels';
import { SchoolIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { displayRoleName } from '@/utils/roleLadder';
import { SIGNUP_STEPS } from '../signup-rules';
import SocialSignOut from '../shared/SocialSignOut';
import { useSignupStep5Model } from './useSignupStep5Model';
import styles from './step5.module.css';

/**
 * Sign-up step 5 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepFiveScreen): where you start.
 * The ladder (the landing's and the intro's) shows roles are earned; the offered role (today only
 * Student) is chosen for the person. The view draws `useSignupStep5Model`.
 */
export default function SignUpStep5() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const model = useSignupStep5Model();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  useEffect(() => {
    if (model.needsStep1 && isTop) nav.go('step1');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.needsStep1, isTop]);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!model.canContinue) return;
    model.advance();
    nav.push('step6');
  };

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()}>
      <AuthStepProgress step={5} total={SIGNUP_STEPS} />
      <AuthHeading title={t('signup_role_title')} subtitle={t('roles_earned_note')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <RoleLadderPanel className={styles.ladder} />

        <p className={styles.groupLabel}>{t('signup_role_label')}</p>
        {model.state === 'data' ? (
          <RadioGroup
            name="role"
            value={model.role?.roles_id}
            onChange={(id) => {
              const role = model.roles.find((r) => r.roles_id === id);
              if (role) model.chooseRole(role);
            }}
            options={model.roles.map((role) => ({
              value: role.roles_id,
              label: <AuthChoiceLabel icon={<SchoolIcon />} title={displayRoleName(role.roles_identity, lang)} />,
            }))}
            classNames={authChoiceClasses}
          />
        ) : model.state === 'loading' ? (
          <p className={styles.status} role="status">{t('loading')}</p>
        ) : (
          <div className={styles.status} role="alert">
            <p>{t('picker_failed')}</p>
            <button type="button" className={actions.secondary} onClick={model.retry}>{t('try_again')}</button>
          </div>
        )}

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue}>
          {t('continue')}
        </button>
      </form>
      <SocialSignOut />
    </AuthShell>
  );
}
