'use client';

import { useState } from 'react';
import { Keypad, PinInput } from '@academix-admin/pin-input';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { momentWords } from '@/utils/moment-words';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import SecurityFrame from '../security-shared/SecurityFrame';
import { resetPin, savePin } from '../security-shared/security-service';
import secure from '../security-shared/security.module.css';
import { anotherPin, backPin, forgotPin, pinAsks, refusedPin, savedPin, startPin, typePin, type PinFlow, type PinTrouble } from './pin-flow';
import styles from './pin-management.module.css';
import { useStepBack } from '@/hooks/useStepBack';

export const DeleteKeyIcon = () => (
  <svg width="26" height="26" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M22 3H7c-.7 0-1.2.3-1.6.9L0 12l5.4 8.1c.4.5.9.9 1.6.9h15a2 2 0 0 0 2-2V5a2 2 0 0 0-2-2zm-3 12.6L17.6 17 14 13.4 10.4 17 9 15.6l3.6-3.6L9 8.4 10.4 7l3.6 3.6L17.6 7 19 8.4 15.4 12z" /></svg>
);

const TITLE = { current: 'sec_pin_ask_current', new: 'sec_pin_ask_new', again: 'sec_pin_ask_again' } as const;
const NOTE = { current: 'sec_pin_ask_current_note', new: 'signup_pin_help', again: 'sec_pin_ask_again_note' } as const;

/**
 * Create or change the PIN, after the code (owner, 27 Dec 2026): one PIN a screen on the lock's own keypad, and the sixth digit
 * moves on. A forgotten one is replaced without it, since the code was just typed; withdrawals then wait 24 hours. Whatever is refused says why (tries left, locked until when) at the question it is about. The PINs stay in this
 * page's memory only. The app's SecurityPinScreen is the same.
 */
export default function PinManagement({ isNew }: { isNew: boolean }) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const title = t(isNew ? 'sec_create_pin' : 'sec_change_pin');
  nav.title(title);
  const { userData } = useUserData();
  const { markSet } = useHasLoginPin(userData?.usersId);
  const [flow, setFlow] = useState<PinFlow>(() => startPin(isNew));
  // Counts the questions asked, so the boxes start afresh with each one and never while a PIN is being typed.
  const [turn, setTurn] = useState(0);
  const ask = (f: PinFlow) => { setFlow(f); setTurn((n) => n + 1); };
  const [busy, setBusy] = useState(false);
  const [shown, setShown] = useState(false);
  // On a phone the keypad here does the typing: focus would lift the phone's own keyboard over it.
  const [keys] = useState(() => typeof window !== 'undefined' && window.matchMedia('(hover: hover) and (pointer: fine)').matches);

  const save = async (f: PinFlow) => {
    setBusy(true);
    const result = f.forgot ? await resetPin(f.next) : await savePin(f.isNew, f.current, f.next);
    setBusy(false);
    const refused = typeof result === 'object' && 'kind' in result ? result : null;
    if (!refused || refused.kind === 'exists') markSet();
    setShown(false);
    ask(refused ? refusedPin(f, refused) : savedPin(f, typeof result === 'object' && 'hold' in result ? result.hold : null));
  };
  const type = (typed: string) => {
    if (busy) return;
    const next = typePin(flow, typed);
    if (typed.length === 6 && !next.save) return ask(next.flow);
    setFlow(next.flow);
    if (next.save) void save(next.flow);
  };
  const back = useStepBack(backPin(flow) ? flow.at : null, () => { const to = backPin(flow); if (to) ask(to); else void nav.pop(); });

  const said = (x: PinTrouble) => {
    if (x.kind === 'wrong') return t(x.left === 1 ? 'sec_pin_wrong_one' : 'sec_pin_wrong', { n: x.left });
    if (x.kind === 'locked') return t('sec_pin_locked', { time: new Date(x.until).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' }) });
    return t(({ weak: 'signup_pin_weak', same: 'sec_pin_same', differ: 'sec_pin_differ', exists: 'sec_pin_exists', session: 'sec_pin_session', failed: 'sec_pin_failed', code: 'sec_pin_code_old' } as const)[x.kind]);
  };

  if (flow.at === 'done') return (
    <SecurityFrame title={title} onBack={() => nav.pop()}>
      <div className={styles.done}>
        <PictureCard scene="tech" live>
          <div className={secure.lock} role="status">
            <h2>{t(isNew ? 'sec_card_on' : 'sec_pin_changed')}</h2>
            <p>{flow.hold ? t('sec_pin_reset_note', { when: momentWords(flow.hold, lang) }) : t(isNew ? 'sec_card_on_note' : 'sec_pin_changed_note')}</p>
          </div>
        </PictureCard>
        <FloatingActionSpacer /><FloatingAction label={t('steps_done')} onClick={() => void nav.pop()} align="center" wide />
      </div>
    </SecurityFrame>
  );

  const asks = pinAsks(flow), along = asks.indexOf(flow.at), full = flow.typed.length === 6;
  return (
    <SecurityFrame title={title} onBack={back} busy={busy} wide>
      <div className={styles.page}>
        <div className={styles.ask}>
          <div className={styles.bar} role="progressbar" aria-valuemin={1} aria-valuemax={asks.length} aria-valuenow={along + 1} aria-label={t('steps_progress')}>
            {asks.map((a, i) => <i key={a} data-at={i < along ? 'past' : i === along ? 'now' : undefined} />)}
          </div>
          <div key={flow.at} className={styles.question}>
            <h2 aria-live="polite">{t(flow.at === 'new' && isNew ? 'sec_pin_ask_first' : TITLE[flow.at])}</h2>
            <p>{t(flow.at === 'new' && flow.forgot ? 'sec_pin_forgot_note' : NOTE[flow.at])}</p>
          </div>
          <PinInput
            key={turn}
            value={flow.typed} onChange={type} mask revealed={shown} autoFocus={keys} disabled={busy}
            className={`${styles.boxes} ${shown ? '' : styles.hidden} ${flow.trouble && !full ? styles.shake : ''}`} classNames={{ input: styles.box }}
            inputProps={{ autoComplete: 'off', 'aria-label': t(TITLE[flow.at]), 'aria-invalid': !!flow.trouble && !full, 'data-lpignore': 'true', 'data-1p-ignore': true, 'data-bitwarden-ignore': true }}
          />
          <div className={styles.said}>
            {busy ? <span className={styles.saving} role="status"><i aria-hidden="true" />{t('sec_pin_saving')}</span>
              : flow.trouble ? <p role="alert">{said(flow.trouble)}</p> : null}
            {!busy && full && flow.trouble && (flow.trouble.kind === 'code'
              ? <button type="button" className={styles.again} onClick={() => void nav.pushAndPopUntil('security_verification', (e) => e.key !== 'pin_mangement', { request: 'Pin', isNew: false })}>{t('sec_pin_code_new')}</button>
              : <button type="button" className={styles.again} onClick={() => void save(flow)}>{t('try_again')}</button>)}
            {!busy && flow.at === 'current' && <button type="button" onClick={() => ask(forgotPin())}>{t('sec_pin_forgot')}</button>}
            {!busy && !full && flow.at === 'again' && <button type="button" onClick={() => ask(anotherPin(flow))}>{t('sec_pin_another')}</button>}
          </div>
        </div>
        <Keypad
          value={flow.typed} onChange={type} disabled={busy} showMaskToggle backspaceLabel={<DeleteKeyIcon />} revealed={shown} onToggleReveal={setShown}
          classNames={{ keypad: styles.pad, grid: styles.grid, button: styles.key, backspace: styles.quiet, toggle: styles.quiet }}
        />
      </div>
    </SecurityFrame>
  );
}
