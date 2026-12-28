'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { RadioGroup } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import AuthShell, { AuthChoiceLabel, AuthHeading, authChoiceClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { MailIcon, PhoneIcon } from '@/components/Icons/Icons';
import { useSignupVerificationModel } from './useSignupVerificationModel';

/**
 * Sign-up verification (ACADEMIX_PLAN 5.4 pair E5, the app's UserVerificationScreen): where the code
 * goes, the same cards as recovery. Sending creates the account; the code screen comes next.
 */
export default function Verification() {
  const { t } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useSignupVerificationModel();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  // The password and PIN are in memory only: after a reload, step 7 asks for them again. `popUntil`
  // goes back in place; `go` would replace the stack, and the sign-up stack clears its answers then.
  useEffect(() => {
    if (!isTop) return;
    if (model.needsStep1) nav.go('step1');
    else if (model.needsStep5) nav.popUntil((entry) => entry.key === 'step5');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.needsStep1, model.needsStep5, isTop]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    closeError();
    const sent = await model.send();
    if (!sent) return;
    if (sent.result.kind === 'sent') {
      await nav.pushAndPopUntil('otp', (entry) => entry.key === 'step1', {
        verificationType: sent.sentTo.loginType,
        verificationValue: sent.sentTo.value,
        verificationRequest: 'SignUp',
      });
      await model.finish();
    } else if (sent.result.kind === 'wait') showError(t('sign_up_wait'));
    else {
      if (sent.result.error) console.error(sent.result.error);
      showError(sent.result.message || t('unable_to_create_account'));
    }
  };

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.busy}>
      <AuthHeading title={t('recovery_title')} subtitle={t('recovery_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <RadioGroup
          name="verification"
          value={model.channel}
          onChange={(value) => { closeError(); model.choose(value); }}
          options={[
            { value: 'email', label: <AuthChoiceLabel icon={<MailIcon />} title={t('recovery_by_email')} detail={model.email} /> },
            { value: 'phone', label: <AuthChoiceLabel icon={<PhoneIcon />} title={t('recovery_by_phone')} detail={model.phone} /> },
          ]}
          classNames={authChoiceClasses}
        />

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('send_code')}
        </button>
      </form>
    </AuthShell>
  );
}
