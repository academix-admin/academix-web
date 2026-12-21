'use client';

import { useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { AuthHeading, AuthPinField, authStyles } from '@/components/AuthShell/AuthShell';
import { pinState, type PinState } from '@/utils/pin-rules';
import SecurityFrame from '../security-shared/SecurityFrame';
import { savePin } from '../security-shared/security-service';
import styles from '../security-shared/security.module.css';

/**
 * Create or change the PIN (ACADEMIX_PLAN 5.4b, 21 Dec), after the code: six boxes for each PIN, as
 * sign-up's PIN step, with the same rules (pin-rules: digits only, nothing guessable like 123456).
 * Changing asks for the current PIN first. The PINs stay in this page's memory only. The app's
 * SecurityPinScreen is the same.
 */
export default function PinManagement({ isNew, returnGroup }: { isNew: boolean; returnGroup?: string }) {
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_pin_management'));
  const { userData } = useUserData();
  const { markSet } = useHasLoginPin(userData?.usersId);

  const [current, setCurrent] = useState('');
  const [pin, setPin] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const state: PinState = pinState(pin);
  const currentOk = isNew || pinState(current) === 'ok' || pinState(current) === 'weak';
  const match = confirm.length === 6 ? (confirm === pin ? 'match' : 'mismatch') : 'none';
  const canSave = currentOk && state === 'ok' && match === 'match' && !busy;

  const leave = async () => {
    if (returnGroup) {
      nav.pop();
      await nav.goToGroupId(returnGroup);
    } else nav.pop();
  };

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!canSave) return;
    setBusy(true);
    setError('');
    const result = await savePin(isNew, current, pin);
    setBusy(false);
    if (result.kind === 'done') {
      setCurrent(''); setPin(''); setConfirm('');
      if (isNew) markSet();
      await leave();
      return;
    }
    if (result.kind === 'noSession') setError(t('authentication_error'));
    else if (result.kind === 'refused') setError(result.message || t(isNew ? 'failed_to_create_pin' : 'failed_to_change_pin'));
    else setError(t('unexpected_error'));
  };

  const newHelp =
    state === 'weak' ? t('signup_pin_weak')
      : state === 'invalid' ? t('signup_pin_digits')
        : state === 'ok' ? t('signup_pin_ok')
          : t('signup_pin_help');

  return (
    <SecurityFrame
      title={t('security_page_title')}
      onBack={() => (returnGroup ? nav.goToGroupId(returnGroup) : nav.pop())}
      busy={busy}
    >
      <AuthHeading title={isNew ? t('sec_create_pin') : t('sec_change_pin')} subtitle={t('signup_pin_subtitle')} />
      <form className={authStyles.form} onSubmit={save}>
        {!isNew && (
          <AuthPinField
            id="current-pin"
            label={t('sec_pin_current')}
            value={current}
            onChange={(v) => { setError(''); setCurrent(v); }}
            autoFocus
            disabled={busy}
          />
        )}
        <AuthPinField
          id="new-pin"
          label={t('sec_pin_new')}
          value={pin}
          onChange={(v) => { setError(''); setPin(v); }}
          autoFocus={isNew}
          disabled={busy}
          status={state === 'weak' || state === 'invalid' ? 'error' : state === 'ok' ? 'valid' : 'default'}
          helperText={newHelp}
        />
        <AuthPinField
          id="confirm-pin"
          label={t('sec_pin_confirm')}
          value={confirm}
          onChange={(v) => { setError(''); setConfirm(v); }}
          disabled={busy}
          status={match === 'mismatch' ? 'error' : match === 'match' ? 'valid' : 'default'}
          helperText={match === 'mismatch' ? t('pins_do_not_match') : match === 'match' ? t('pins_match') : undefined}
        />
        {error && <p className={styles.error} role="alert">{error}</p>}
        <button type="submit" className={authStyles.primary} disabled={!canSave}>
          {busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('sec_pin_save')}
        </button>
      </form>
    </SecurityFrame>
  );
}
