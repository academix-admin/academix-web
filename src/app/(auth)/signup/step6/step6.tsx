'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthStepProgress, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import actions from '@/styles/actions.module.css';
import { SIGNUP_STEPS } from '../signup-rules';
import SocialSignOut from '../shared/SocialSignOut';
import { useSignupStep6Model, type InviterState } from './useSignupStep6Model';
import styles from './step6.module.css';

const HELP: Partial<Record<InviterState, string>> = {
  invalid: 'signup_username_format',
  self: 'signup_invite_self',
  checking: 'signup_username_checking',
  notFound: 'signup_invite_not_found',
  failed: 'signup_username_failed',
};

/** Initials for the friend's circle: the first letters of up to two names. */
const initials = (names: string) =>
  names.trim().split(/\s+/).slice(0, 2).map((n) => n.charAt(0).toUpperCase()).join('');

/**
 * Sign-up step 6 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepSixScreen): who invited you,
 * optional. Typing a username finds the friend; their card shows who you will be connected to.
 */
export default function SignUpStep6() {
  const { t } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const model = useSignupStep6Model();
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
    nav.push('step7');
  };

  const status = model.state === 'found' ? 'valid' : HELP[model.state] && model.state !== 'checking' ? 'error' : 'default';
  const help = HELP[model.state];

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()}>
      <AuthStepProgress step={6} total={SIGNUP_STEPS} />
      <AuthHeading title={t('signup_invite_title')} subtitle={t('signup_invite_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        {model.referral ? (
          <div className={styles.friend} aria-live="polite">
            <span className={styles.avatar} aria-hidden="true">{initials(model.referral.users_names)}</span>
            <span className={styles.words}>
              <span className={styles.by}>{t('signup_invite_by')}</span>
              <span className={styles.name}>{model.referral.users_names}</span>
              <span className={styles.handle}>{model.referral.users_username}</span>
            </span>
            <button type="button" className={actions.link} onClick={model.remove}>{t('remove')}</button>
          </div>
        ) : null}
        {model.referral && model.fromQuiz ? (
          <p className={styles.fromQuiz}>{t('signup_invite_from_quiz', { title: model.fromQuiz })}</p>
        ) : null}
        {model.referral ? null : (
          <TextInput
            id="inviter"
            name="inviter"
            label={t('signup_invite_label')}
            hint={t('signup_username_hint')}
            value={model.text}
            onChange={(_, e) => model.type(e.target.value)}
            prefix="@"
            autoCapitalize="none"
            status={status}
            helperText={help ? t(help) : undefined}
            classNames={authFieldClasses(status)}
          />
        )}

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue}>
          {model.referral ? t('continue') : t('skip_text')}
        </button>
      </form>
      <SocialSignOut />
    </AuthShell>
  );
}
