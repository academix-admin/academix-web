'use client';

import { useEffect } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { PinInput } from '@academix-admin/pin-input';
import { useLanguage } from '@/context/LanguageContext';
import { useOtpModel, type CodeState } from '../../../../(auth)/shared/otp/useOtpModel';
import { countdown } from '../../../../(auth)/shared/otp/otp-service';
import steps from '../pin-management/pin-management.module.css';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

const SAID: Partial<Record<CodeState, string>> = { wrong: 'otp_wrong', regionBlocked: 'region_blocked', failed: 'network_error', resendFailed: 'resend_failed', tooSoon: 'otp_too_soon' };

/**
 * The code (owner, 28 Dec 2026): six boxes, checked when the sixth is in. A wrong one shakes and clears; a new code can be asked for after
 * the countdown, or another way to get it at any time. The check, the wait and the words are sign-in's (useOtpModel, 'Recovery'). A right
 * code opens the new PIN or password. The app's SecurityCodeScreen is the same.
 */
export default function SecurityOtp({ request, verification, value, isNew }: { request: 'Pin' | 'Password'; verification: 'Email' | 'Phone'; value: string; isNew: boolean }) {
  const { t, tNode, lang } = useLanguage();
  const nav = useNav();
  const title = t(request === 'Password' ? 'sec_change_password' : isNew ? 'sec_create_pin' : 'sec_change_pin');
  nav.title(title);
  const isTop = nav.isTop();
  const model = useOtpModel('Recovery', verification === 'Email' ? 'UserLoginType.email' : 'UserLoginType.phone', value, lang, undefined, { clearWrong: true });

  // Opened with no code on its way (a reload after the countdown's time): back to where it was asked for.
  useEffect(() => {
    if (model.expired && isTop) nav.pop();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- nav is stable for this page.
  }, [model.expired, isTop]);

  const type = async (next: string) => {
    if ((await model.enter(next))?.kind !== 'reset') return;
    if (request === 'Pin') void nav.pushAndPopUntil('pin_mangement', (e) => e.key !== 'security_otp', { isNew });
    else void nav.pushAndPopUntil('password_management', (e) => e.key === 'security_page');
  };
  const another = () => void nav.pushAndPopUntil('security_verification', (e) => e.key !== 'security_otp', { request, isNew });
  const said = SAID[model.state], wrong = model.state === 'wrong';

  return (
    <SecurityFrame title={title} onBack={() => nav.pop()} busy={model.checking || model.resending}>
      <form className={steps.ask} onSubmit={(e) => e.preventDefault()}>
        <div className={steps.question}><h2>{t('otp_title')}</h2><p>{tNode('otp_subtitle', { value: <strong className={styles.to}>{value}</strong> })}</p></div>
        <PinInput
          key={model.turn}
          value={model.code} onChange={(v) => void type(v)} autoFocus disabled={model.checking}
          className={`${steps.boxes} ${wrong ? steps.shake : ''}`} classNames={{ input: steps.box }}
          inputProps={{ autoComplete: 'one-time-code', 'aria-label': t('otp_code_label'), 'aria-invalid': wrong, 'aria-describedby': 'code-said' }}
        />
        <div id="code-said" className={steps.said} aria-live="polite">
          {model.checking ? <span className={steps.saving}><i aria-hidden="true" />{t('otp_checking')}</span>
            : said ? <p role="alert">{t(said)}</p>
            : <span className={styles.hint}>{t(model.state === 'resent' ? 'otp_resent' : verification === 'Email' ? 'otp_help' : 'otp_help_text')}</span>}
        </div>
        <div className={styles.other}>
          {model.remaining > 0
            ? <span>{t('otp_resend_in', { time: countdown(model.remaining) })}</span>
            : <button type="button" onClick={() => void model.resend()} disabled={model.resending || model.checking}>{t('resend')}</button>}
          <button type="button" onClick={another} disabled={model.checking}>{t('sec_another_way')}</button>
        </div>
      </form>
    </SecurityFrame>
  );
}
