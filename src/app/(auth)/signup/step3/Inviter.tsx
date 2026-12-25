'use client';

import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import actions from '@/styles/actions.module.css';
import type { InviterState, useInviterModel } from './useInviterModel';
import styles from './inviter.module.css';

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
 * Who invited you (the app's SignUpInviter): a link that opens a field, or the friend's card. A friend's
 * link fills it in, so most people never type here.
 */
export default function Inviter({ model }: { model: ReturnType<typeof useInviterModel> }) {
  const { t } = useLanguage();
  const status = model.state === 'found' ? 'valid' : HELP[model.state] && model.state !== 'checking' ? 'error' : 'default';
  const help = HELP[model.state];

  if (model.referral) {
    return (
      <>
        <div className={styles.friend} aria-live="polite">
          <span className={styles.avatar} aria-hidden="true">{initials(model.referral.users_names)}</span>
          <span className={styles.words}>
            <span className={styles.by}>{t('signup_invite_by')}</span>
            <span className={styles.name}>{model.referral.users_names}</span>
            <span className={styles.handle}>{model.referral.users_username}</span>
          </span>
          <button type="button" className={actions.link} onClick={model.remove}>{t('remove')}</button>
        </div>
        {model.fromQuiz ? <p className={styles.fromQuiz}>{t('signup_invite_from_quiz', { title: model.fromQuiz })}</p> : null}
      </>
    );
  }
  if (!model.open && model.state !== 'checking') {
    return <button type="button" className={`${actions.link} ${styles.ask}`} onClick={model.show}>{t('signup_invite_add')}</button>;
  }
  return (
    <TextInput
      id="inviter"
      name="inviter"
      label={t('signup_invite_label')}
      hint={t('signup_username_hint')}
      value={model.text}
      onChange={(_, e) => model.type(e.target.value)}
      prefix="@"
      autoCapitalize="none"
      autoFocus={model.open}
      status={status}
      helperText={help ? t(help) : undefined}
      classNames={authFieldClasses(status)}
    />
  );
}
