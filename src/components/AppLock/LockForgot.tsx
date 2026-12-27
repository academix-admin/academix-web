'use client';

import { useState } from 'react';
import { Keypad, PinInput } from '@academix-admin/pin-input';
import { useLanguage } from '@/context/LanguageContext';
import { momentWords } from '@/utils/moment-words';
import { resendCode, verifyCode, type OtpChannel } from '@/app/(auth)/shared/otp/otp-service';
import { resetPin } from '@/app/(secondary)/main/profile-stack/security-shared/security-service';
import { anotherPin, forgotPin, refusedPin, savedPin, typePin, type PinFlow, type PinTrouble } from '@/app/(secondary)/main/profile-stack/pin-management/pin-flow';
import styles from './AppLock.module.css';

/** Where this account's codes go: its email, or its phone when it has none. */
export type LockContact = { channel: OtpChannel; value: string };

type Step = 'ask' | 'code' | 'pin';

/**
 * A PIN forgotten at the lock (_pin_01_reset, owner 27 Dec 2026), put right without leaving it: a code to the email or phone, a new
 * PIN, the same one again, and Academix opens. A right code is a new sign-in, so nothing here needs the old PIN; the server keeps
 * withdrawals waiting 24 hours. The app's LockForgot is the same.
 */
export default function LockForgot({ contact, onOpen }: { contact: LockContact; onOpen: () => void }) {
  const { t, lang } = useLanguage();
  const [step, setStep] = useState<Step>('ask');
  const [code, setCode] = useState('');
  const [flow, setFlow] = useState<PinFlow>(forgotPin);
  const [turn, setTurn] = useState(0);      // the boxes start afresh with each question
  const [busy, setBusy] = useState(false);
  const [shown, setShown] = useState(false);
  const [said, setSaid] = useState<{ text: string; bad: boolean } | null>(null);
  const bad = (text: string) => setSaid({ text, bad: true });
  const ask = (f: PinFlow) => { setFlow(f); setTurn((n) => n + 1); };

  const send = async () => {
    if (busy) return;
    setBusy(true); setSaid(null);
    const sent = await resendCode('Recovery', contact.channel, contact.value);
    setBusy(false); setCode('');
    if (sent.kind !== 'sent') return bad(t('sec_send_failed'));
    if (step !== 'ask') setSaid({ text: t('otp_resent'), bad: false });
    setStep('code');
  };

  const typeCode = async (typed: string) => {
    if (busy) return;
    setCode(typed); setSaid(null);
    if (typed.length < 6) return;
    setBusy(true);
    const right = await verifyCode('Recovery', contact.channel, contact.value, typed, lang);
    setBusy(false); setCode('');
    if (right.kind === 'verified') { ask(forgotPin()); setStep('pin'); return; }
    bad(t(right.kind === 'wrong' ? 'incorrect_code' : right.kind === 'regionBlocked' ? 'region_blocked' : 'network_error'));
  };

  const save = async (f: PinFlow) => {
    setBusy(true); setSaid(null);
    const result = await resetPin(f.next);
    setBusy(false); setShown(false);
    ask('kind' in result ? refusedPin(f, result) : savedPin(f, result.hold));
  };
  const typePinHere = (typed: string) => {
    if (busy) return;
    const next = typePin(flow, typed);
    if (typed.length === 6 && !next.save) return ask(next.flow);
    setFlow(next.flow);
    if (next.save) void save(next.flow);
  };
  const why = (x: PinTrouble) => t(({ weak: 'signup_pin_weak', differ: 'sec_pin_differ', code: 'sec_pin_code_old', session: 'sec_pin_code_old' } as Record<string, string>)[x.kind] ?? 'sec_pin_failed');

  if (step === 'ask' || flow.at === 'done') {
    const done = flow.at === 'done';
    return (
      <div className={`${styles.top} ${styles.telling} ${done ? styles.finished : ''}`}>
        <h2 className={styles.title}>{t(done ? 'sec_pin_changed' : 'sec_pin_forgot')}</h2>
        <p className={styles.tell} role={done ? 'status' : undefined}>
          {done ? (flow.hold ? t('sec_pin_reset_note', { when: momentWords(flow.hold, lang) }) : t('sec_pin_changed_note')) : t('lock_forgot_note', { value: contact.value })}
        </p>
        <button type="button" className={styles.main} disabled={busy} onClick={done ? onOpen : () => void send()}>
          {busy ? <span className={styles.spinner} role="status" aria-label={t('loading')} /> : t(done ? 'lock_open' : 'sec_send_code')}
        </button>
        <div className={styles.statusLine} aria-live="polite">{said && <span className={styles.error}>{said.text}</span>}</div>
      </div>
    );
  }

  const pin = step === 'pin', typed = pin ? flow.typed : code, full = typed.length === 6, onChange = pin ? typePinHere : (v: string) => void typeCode(v);
  const trouble = pin ? flow.trouble : null, stale = trouble?.kind === 'code' || trouble?.kind === 'session';
  const title = !pin ? t('otp_title') : t(flow.at === 'again' ? 'sec_pin_ask_again' : 'sec_pin_ask_new');
  return (
    <>
      <div className={styles.top}>
        <h2 className={styles.title} aria-live="polite">{title}</h2>
        <p className={styles.subtitle}>{!pin ? t('otp_subtitle', { value: contact.value }) : t(flow.at === 'again' ? 'sec_pin_ask_again_note' : 'signup_pin_help')}</p>
        <PinInput
          key={`${step}${turn}`} length={6} value={typed} onChange={onChange} mask={pin} revealed={!pin || shown} autoFocus={false} disabled={busy}
          inputProps={{ 'aria-label': title, 'aria-invalid': !!trouble || !!said?.bad }} classNames={{ container: `${styles.pinContainer} ${pin && !shown ? styles.hidden : ''}`, input: styles.pinBox }}
        />
        <div className={styles.statusLine} aria-live="polite">
          {busy ? <span className={styles.status}><span className={styles.spinner} aria-hidden="true" />{t(pin ? 'sec_pin_saving' : 'otp_checking')}</span>
            : trouble ? <span className={styles.error}>{why(trouble)}</span>
            : said ? <span className={said.bad ? styles.error : styles.status}>{said.text}</span> : null}
        </div>
        {!busy && (!pin ? <button type="button" className={styles.link} onClick={() => void send()}>{t('resend')}</button>
          : stale ? <button type="button" className={styles.link} onClick={() => { setSaid(null); setStep('ask'); }}>{t('sec_pin_code_new')}</button>
          : full && trouble ? <button type="button" className={styles.link} onClick={() => void save(flow)}>{t('try_again')}</button>
          : flow.at === 'again' ? <button type="button" className={styles.link} onClick={() => ask(anotherPin(flow))}>{t('sec_pin_another')}</button>
          : null)}
      </div>
      <div className={styles.keypadSection}>
        <Keypad
          value={typed} onChange={onChange} length={6} disabled={busy} showMaskToggle={pin} revealed={shown} onToggleReveal={setShown}
          classNames={{ keypad: styles.keypad, grid: styles.keypadGrid, button: styles.key, backspace: styles.keyMuted, toggle: styles.keyMuted }}
        />
      </div>
    </>
  );
}
