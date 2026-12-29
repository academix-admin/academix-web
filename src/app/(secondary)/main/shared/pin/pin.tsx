'use client';

import { useEffect, useRef, useState } from 'react';
import { Keypad, PinInput } from '@academix-admin/pin-input';
import { useNav, useObject } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import type { PinData } from '@/models/pin-data';
import SecurityFrame from '../../profile-stack/security-shared/SecurityFrame';
import { DeleteKeyIcon } from '../../profile-stack/pin-management/pin-management';
import styles from '../../profile-stack/pin-management/pin-management.module.css';

/**
 * The PIN before money moves: what it is for, six boxes, the lock's own keypad. The same page as Change PIN, so a person meets one PIN
 * screen in the whole app. The page that asked hands over `pin_controller` and does the work; the sixth digit goes back to it, once.
 */
export default function Pin() {
  const { t } = useLanguage();
  const nav = useNav();
  const [typed, setTyped] = useState('');
  const [shown, setShown] = useState(false);
  const [keys] = useState(() => typeof window !== 'undefined' && window.matchMedia('(hover: hover) and (pointer: fine)').matches);
  const asker = useObject<PinData>('pin_controller', { scope: 'pin_scope' });
  const sent = useRef(false);
  nav.title(t('pin_text'));

  // Opened with nothing waiting for it (a reload on this page): back to where they came from.
  useEffect(() => {
    if (asker.isProvided && !asker.getter().inUse) void nav.pop();
  }, [asker.isProvided]);

  const type = (v: string) => {
    if (sent.current) return;
    setTyped(v);
    if (v.length !== 6 || !asker.isProvided) return;
    sent.current = true;
    const { action } = asker.getter();
    void nav.pop().then(() => requestAnimationFrame(() => void action(v)));
  };
  const what = asker.isProvided ? asker.getter().what : undefined;

  return (
    <SecurityFrame title={t('pin_text')} onBack={() => void nav.pop()} wide>
      <div className={styles.page}>
        <div className={styles.ask}>
          <div className={styles.question}>
            <h2>{t('pin_ask')}</h2>
            {what && <p className={styles.what}>{what}</p>}
          </div>
          <PinInput
            value={typed} onChange={type} mask revealed={shown} autoFocus={keys}
            className={`${styles.boxes} ${shown ? '' : styles.hidden}`} classNames={{ input: styles.box }}
            inputProps={{ autoComplete: 'off', 'aria-label': t('six_digit_pin'), 'data-lpignore': 'true', 'data-1p-ignore': true, 'data-bitwarden-ignore': true }}
          />
          <div className={styles.said}>
            <button type="button" onClick={() => void nav.pushAndPopUntil('security_verification', (e) => e.key !== 'pin', { request: 'Pin', isNew: false })}>{t('sec_pin_forgot')}</button>
          </div>
        </div>
        <Keypad
          value={typed} onChange={type} showMaskToggle backspaceLabel={<DeleteKeyIcon />} revealed={shown} onToggleReveal={setShown}
          classNames={{ keypad: styles.pad, grid: styles.grid, button: styles.key, backspace: styles.quiet, toggle: styles.quiet }}
        />
      </div>
    </SecurityFrame>
  );
}
