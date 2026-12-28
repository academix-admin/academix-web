'use client';

import { useRef, useState } from 'react';
import { TextInput } from '@academix-admin/forms';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useNav } from '@academix-admin/navigation-stack';
import { AuthPasswordChecklist } from '@/components/AuthShell/AuthShell';
import { useLanguage } from '@/context/LanguageContext';
import { useDeviceSessions } from '@/lib/stacks/device-sessions-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { NEW_PASSWORD_MIN_LENGTH } from '@/utils/password-rules';
import { setNewPassword } from '../../../../(auth)/login/recovery/recovery-service';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import SecurityFrame from '../security-shared/SecurityFrame';
import secure from '../security-shared/security.module.css';
import steps from '../pin-management/pin-management.module.css';
import { backPassword, nextPassword, passwordRefusal, refusedPassword, savedPassword, startPassword, typePassword, type PasswordFlow } from './password-flow';
import styles from './password-management.module.css';
import { useStepBack } from '@/hooks/useStepBack';

const SAID = { rules: 'sec_password_need', same: 'sec_password_same', weak: 'sec_password_weak', differ: 'sec_password_differ', code: 'sec_pin_code_old', failed: 'sec_password_failed' } as const;

/**
 * A new password, after the code (owner, 27 Dec 2026): one question a screen, the rules filling in under it, and a reason for every
 * refusal. The sign-in service signs out everywhere else in the same step, so the page says it before and after. The password stays in
 * this page's memory only. The app's SecurityPasswordScreen is the same.
 */
export default function PasswordManagement() {
  const { t } = useLanguage();
  const nav = useNav();
  const title = t('sec_change_password');
  nav.title(title);
  const { userData } = useUserData();
  const { onlyHere } = useDeviceSessions();
  const [flow, setFlow] = useState(startPassword);
  const [shown, setShown] = useState(false);
  const [busy, setBusy] = useState(false);
  // One field for both questions, so a phone's keyboard stays up between them.
  const field = useRef<HTMLInputElement>(null);
  // On a phone, focus on arrival would lift the keyboard while the page is still sliding in.
  const [keys] = useState(() => typeof window !== 'undefined' && window.matchMedia('(hover: hover) and (pointer: fine)').matches);

  const save = async (f: PasswordFlow) => {
    setBusy(true);
    const said = await setNewPassword(f.password);
    setBusy(false);
    if (said.kind === 'done') { setShown(false); setFlow(savedPassword()); onlyHere(); return; }
    if (said.kind === 'failed') console.error('save password', said.error);
    setFlow(refusedPassword(f, said.kind === 'samePassword' ? 'same' : passwordRefusal((said.error as { code?: string } | undefined)?.code)));
  };
  const go = () => {
    if (busy) return;
    const next = nextPassword(flow, shown);
    setFlow(next.flow);
    if (next.save) return void save(next.flow);
    if (next.flow.at !== flow.at) setShown(false);
    field.current?.focus();
  };
  const back = useStepBack(backPassword(flow) ? flow.at : null, () => { const to = backPassword(flow); if (to) { setFlow(to); setShown(false); } else void nav.pop(); });

  if (flow.at === 'done') return (
    <SecurityFrame title={title} onBack={() => nav.pop()}>
      <div className={steps.done}>
        <PictureCard scene="tech" live>
          <div className={secure.lock} role="status"><h2>{t('sec_password_changed')}</h2><p>{t('sec_password_changed_note')}</p></div>
        </PictureCard>
        <FloatingActionSpacer /><FloatingAction label={t('steps_done')} onClick={() => void nav.pop()} align="center" wide />
      </div>
    </SecurityFrame>
  );

  const again = flow.at === 'again', ask = t(again ? 'sec_pin_ask_again' : 'sec_password_title');
  // Showing means it was read, so it is saved from the first question.
  const saves = again || shown;
  return (
    <SecurityFrame title={title} onBack={back} busy={busy} wide>
      <form className={styles.page} onSubmit={(e) => { e.preventDefault(); go(); }}>
        <div className={steps.ask}>
          <div className={steps.bar} role="progressbar" aria-valuemin={1} aria-valuemax={2} aria-valuenow={again ? 2 : 1} aria-label={t('steps_progress')}>
            <i data-at={again ? 'past' : 'now'} /><i data-at={again ? 'now' : undefined} />
          </div>
          <div key={flow.at} className={steps.question}><h2 aria-live="polite">{ask}</h2><p>{t(again ? 'sec_pin_ask_again_note' : 'sec_password_subtitle')}</p></div>
          {/* For password managers: whose password this is. */}
          <input type="text" name="username" autoComplete="username" value={userData?.usersEmail || userData?.usersPhone || ''} hidden readOnly aria-hidden="true" />
          <TextInput
            ref={field} autoFocus={keys} id="new-password" name="password" type={shown ? 'text' : 'password'} autoComplete="new-password" autoCapitalize="none" enterKeyHint={saves ? 'done' : 'next'}
            value={again ? flow.again : flow.password} onChange={(v) => setFlow(typePassword(flow, v))} disabled={busy}
            suffix={<button type="button" className={styles.show} aria-pressed={shown} aria-label={`${t(shown ? 'pin_hide' : 'pin_show')}: ${ask}`} onClick={() => setShown(!shown)}>{t(shown ? 'pin_hide' : 'pin_show')}</button>}
            inputProps={{ 'aria-label': ask, 'aria-invalid': !!flow.trouble && flow.trouble !== 'failed' && flow.trouble !== 'code', 'aria-describedby': 'password-said', spellCheck: false, autoCorrect: 'off' }}
            classNames={{ field: `${styles.box} ${flow.trouble && flow.trouble !== 'failed' && flow.trouble !== 'code' ? styles.wrong : ''}`, input: styles.input, suffix: styles.suffix }}
          />
          <div id="password-said" className={steps.said}>
            {flow.trouble && <p role="alert">{t(SAID[flow.trouble])}</p>}
            {flow.trouble === 'code' && <button type="button" className={steps.again} onClick={() => void nav.pushAndPopUntil('security_verification', (e) => e.key === 'security_page', { request: 'Password' })}>{t('sec_pin_code_new')}</button>}
            {again && !flow.trouble && <button type="button" onClick={back}>{t('sec_password_another')}</button>}
          </div>
        </div>
        {!again && <div className={styles.rules}><h3>{t('rules_title')}</h3><AuthPasswordChecklist password={flow.password} minLength={NEW_PASSWORD_MIN_LENGTH} /></div>}
        <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
      </form>
      {flow.trouble !== 'code' && <><FloatingActionSpacer /><FloatingAction label={t(flow.trouble === 'failed' ? 'try_again' : saves ? 'sec_password_save' : 'steps_next')} onClick={go} align="center" wide loading={busy} /></>}
    </SecurityFrame>
  );
}
