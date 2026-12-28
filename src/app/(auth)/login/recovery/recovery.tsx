'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { RadioGroup, TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthChoiceLabel, AuthHeading, authChoiceClasses, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { MailIcon, PhoneIcon } from '@/components/Icons/Icons';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { useRecoveryModel } from './useRecoveryModel';

/**
 * Recovery (ACADEMIX_PLAN 5.4 pair E4, the app's UserRecoveryScreen): where the code goes, then the
 * code. The view draws `useRecoveryModel` and turns its result into the OTP page or a message.
 */
export default function Recovery() {
  const { t } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useRecoveryModel();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  // Opened with nothing to choose (a reload after the stack expired): back to login.
  useEffect(() => {
    if (model.methods.length === 0 && model.hydrated && isTop) nav.popToRoot();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.methods.length, model.hydrated, isTop]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    closeError();
    const sent = await model.send();
    if (!sent) return;
    if (sent.result.kind === 'sent') {
      await nav.pushAndPopUntil('otp', (entry) => entry.key === 'login', {
        verificationType: sent.method.type,
        verificationValue: sent.method.value,
        verificationRequest: 'Recovery',
      });
      model.finish();
    } else if (sent.result.kind === 'wrong') {
      showError(t(sent.method.type === 'UserLoginType.email' ? 'recovery_wrong_email' : 'recovery_wrong_phone'));
    } else if (sent.result.kind === 'wait') {
      showError(t('sign_in_wait'));
    } else {
      if (sent.result.error) console.error(sent.result.error);
      showError(t('error_occurred'));
    }
  };

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.busy}>
      <AuthHeading
        title={t('recovery_title')}
        subtitle={t(!model.chosen?.hint ? 'recovery_subtitle' : model.chosen.type === 'UserLoginType.email' ? 'recovery_type_email' : 'recovery_type_phone')}
      />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <RadioGroup
          name="recovery"
          value={model.chosen?.type}
          onChange={model.choose}
          options={model.methods.map((method) => ({
            value: method.type,
            label:
              method.type === 'UserLoginType.email' ? (
                <AuthChoiceLabel icon={<MailIcon />} title={t('recovery_by_email')} detail={method.value || method.hint} />
              ) : (
                <AuthChoiceLabel icon={<PhoneIcon />} title={t('recovery_by_phone')} detail={method.value || method.hint} />
              ),
          }))}
          classNames={authChoiceClasses}
        />

        {model.chosen?.hint && (
          <TextInput
            id="recoveryContact"
            name="recoveryContact"
            label={t(model.chosen.type === 'UserLoginType.email' ? 'recovery_email_field' : 'recovery_phone_field')}
            value={model.typed}
            onChange={(_, e) => { closeError(); model.setTyped(e.target.value); }}
            inputMode={model.chosen.type === 'UserLoginType.email' ? 'email' : 'tel'}
            autoComplete={model.chosen.type === 'UserLoginType.email' ? 'email' : 'tel'}
            autoCapitalize="none"
            required
            classNames={authFieldClasses(undefined)}
          />
        )}

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={!model.ready || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('send_code')}
        </button>
      </form>
    </AuthShell>
  );
}
