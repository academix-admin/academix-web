'use client';

import { useState } from 'react';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { TextInput } from '@academix-admin/forms';
import { useNav } from '@academix-admin/navigation-stack';
import { PinInput } from '@academix-admin/pin-input';
import { useSelectionController } from '@academix-admin/selection-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { CountryFlag } from '@/components/ChoiceMark/ChoiceMark';
import PageLoading from '@/components/Skeleton/PageLoading';
import PickerSheet, { PickerRow } from '@/components/PickerSheet/PickerSheet';
import { useStepBack } from '@/hooks/useStepBack';
import { filterByText } from '../../../../(auth)/signup/signup-rules';
import { countdown } from '../../../../(auth)/shared/otp/otp-service';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import steps from '../pin-management/pin-management.module.css';
import SecurityFrame from '../security-shared/SecurityFrame';
import security from '../security-shared/security.module.css';
import { useConfirmPhone, type PhoneSaid } from './use-confirm-phone';
import styles from './confirm-phone.module.css';

/**
 * Your phone number (owner, 30 Dec 2026: "use WhatsApp for the phone codes"): the number, then the 6-digit code that came to it on WhatsApp.
 * Opens in place from Edit profile, a gift, a hunt, an advert, tonight's game or a withdrawal, and goes back there. While codes are off
 * (`phone_code_on`) it only saves the number. The app's ConfirmPhoneScreen is the same.
 */
export default function ConfirmPhone() {
  const { t, tNode } = useLanguage();
  const nav = useNav();
  nav.title(t('ph_title'));
  const m = useConfirmPhone();
  const [pickerId, picker, open] = useSelectionController();
  const [query, setQuery] = useState('');
  const back = useStepBack(m.step === 'code' ? 'code' : null, () => (m.step === 'code' ? m.change() : void nav.pop()));
  const say = (s: PhoneSaid) => (s ? t(`ph_s_${s.what}`, { n: String(s.n ?? 0) }) : null);

  if (!m.ready) {
    return (
      <SecurityFrame title={t('ph_title')} onBack={() => nav.pop()}>
        {m.failed ? <div className={styles.failed} role="alert"><p>{t('cf_load_failed')}</p><button type="button" onClick={m.retry}>{t('try_again')}</button></div> : <PageLoading onRetry={m.retry} />}
      </SecurityFrame>
    );
  }

  if (m.step === 'done') {
    return (
      <SecurityFrame title={t('ph_title')} onBack={() => nav.pop()} wide>
        <PictureCard scene="world" live>
          <div className={security.lock} role="status"><h2>{t(m.on ? 'ph_done' : 'ph_saved')}</h2><p>{m.on ? tNode('ph_done_note', { value: <b className={security.to}>{m.sentTo}</b> }) : m.sentTo}</p></div>
        </PictureCard>
        <FloatingActionSpacer />
        <FloatingAction label={t('done')} onClick={() => void nav.pop()} align="center" wide />
      </SecurityFrame>
    );
  }

  if (m.step === 'code') {
    const wrong = m.said?.what === 'wrong', dead = m.said?.what === 'expired';
    return (
      <SecurityFrame title={t('ph_title')} onBack={back} busy={m.busy}>
        <form className={steps.ask} onSubmit={(e) => e.preventDefault()}>
          <div className={steps.question}><h2>{t('otp_title')}</h2><p>{tNode('ph_code_note', { value: <strong className={security.to}>{m.sentTo}</strong> })}</p></div>
          <PinInput
            key={m.turn} value={m.code} onChange={m.type} autoFocus disabled={m.busy}
            className={`${steps.boxes} ${wrong ? steps.shake : ''}`} classNames={{ input: steps.box }}
            inputProps={{ autoComplete: 'one-time-code', 'aria-label': t('otp_code_label'), 'aria-invalid': wrong, 'aria-describedby': 'phone-said' }}
          />
          <div id="phone-said" className={steps.said} aria-live="polite">
            {m.busy ? <span className={steps.saving}><i aria-hidden="true" />{t(m.code.length ? 'otp_checking' : 'ph_sending')}</span>
              : m.said ? <p role="alert">{say(m.said)}</p>
              : <span className={security.hint}>{t(m.again ? 'otp_resent' : 'ph_help')}</span>}
          </div>
          <div className={security.other}>
            {m.left > 0 && !dead ? <span>{t('otp_resend_in', { time: countdown(m.left) })}</span>
              : <button type="button" onClick={m.resend} disabled={m.busy || m.left > 0}>{m.left > 0 ? t('otp_resend_in', { time: countdown(m.left) }) : t('resend')}</button>}
            <button type="button" onClick={back} disabled={m.busy}>{t('ph_change')}</button>
          </div>
        </form>
      </SecurityFrame>
    );
  }

  const length = Number(m.country!.country_phone_digit), need = m.local && !m.whole ? t('signup_phone_short', { n: String(length) }) : null;
  const shown = filterByText(m.countries, query, (c) => [c.country_identity, c.country_phone_code, c.country_two_iso_code]);
  const prefix = <><CountryFlag iso={m.country!.country_two_iso_code} size={28} />{m.country!.country_phone_code}</>;
  return (
    <SecurityFrame title={t('ph_title')} onBack={back} busy={m.busy} wide>
      <div className={styles.cols}>
        <PictureCard scene="world" live>
          <div className={security.lock}><h2>{t(!m.on ? 'ph_ask_off' : m.proved ? 'ph_done' : 'ph_ask')}</h2><p>{t(m.on ? (m.proved ? 'ph_proved_note' : 'ph_note') : 'ph_note_off')}</p></div>
        </PictureCard>
        <form className={styles.number} onSubmit={(e) => { e.preventDefault(); m.go(); }}>
          <TextInput
            id="phone-number" name="phone-number" aria-label={t('phone_number')} hint={'0'.repeat(length)} value={m.local} onChange={m.write} readOnly={m.fixed}
            inputMode="tel" autoComplete="tel" classNames={{ root: styles.boxRoot, field: styles.box, input: styles.input, prefix: styles.prefix }}
            prefix={m.fixed ? <span className={styles.country}>{prefix}</span>
              : <button type="button" className={styles.country} aria-label={`${t('signup_country_label')}: ${m.country!.country_identity}`} onClick={() => { setQuery(''); picker.open(); }}>
                  {prefix}<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M6 9h12l-6 7z" /></svg></button>}
          />
          <p className={m.said ? security.no : security.hint} role={m.said ? 'alert' : undefined}>{say(m.said) ?? need ?? t(m.on ? 'ph_where' : 'ph_only')}</p>
          <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
        </form>
      </div>
      <FloatingActionSpacer />
      <FloatingAction label={t(m.on ? 'ph_send' : 'save_text')} onClick={m.go} disabled={!m.whole || m.proved || (!m.on && m.unchanged)} loading={m.busy} align="center" wide />
      <PickerSheet id={pickerId} isOpen={open} onClose={picker.close} historyRoute="phone-country" title={t('signup_country_label')} searchPlaceholder={t('search_countries')}
        onSearch={setQuery} state={shown.length ? 'data' : 'empty'} onRetry={m.loadCountries}>
        {shown.map((c) => (
          <PickerRow key={c.country_id} title={c.country_identity} detail={c.country_phone_code} mark={<CountryFlag iso={c.country_two_iso_code} size={32} />}
            selected={c.country_id === m.country!.country_id} onClick={() => { m.pick(c); picker.close(); }} />
        ))}
      </PickerSheet>
    </SecurityFrame>
  );
}
