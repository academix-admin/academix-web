import { useState } from 'react';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useSelectionController } from '@academix-admin/selection-viewer';
import { useTheme } from '@/context/ThemeContext';
import { LANGUAGE_NAMES, SUPPORTED_LANGUAGES, useLanguage, type SupportedLang } from '@/context/LanguageContext';
import { hardLocalSignOut } from '@/utils/checkers';
import { dialogLayout } from '@/styles/dialog-layout';
import PickerSheet, { PickerRow } from '@/components/PickerSheet/PickerSheet';
import { LanguageMark } from '@/components/ChoiceMark/ChoiceMark';
import { ComputerIcon, LeaveIcon, MoonIcon, SunIcon } from '@/components/Icons/Icons';
import ProfileMenu from './profile-menu/ProfileMenu';
import styles from './profile-page.module.css';

const LOOKS = [['system', 'pf_look_system', ComputerIcon], ['light', 'pf_look_light', SunIcon], ['dark', 'pf_look_dark', MoonIcon]] as const;

/** Language and light or dark: each row says what it is set to, and a choice counts in the tap. */
export default function Preferences() {
  const { t, lang, setLang } = useLanguage();
  const { storedTheme, setTheme } = useTheme();
  const [langId, langSheet, langOpen] = useSelectionController();
  const [lookId, lookSheet, lookOpen] = useSelectionController();
  const [, look, LookIcon] = LOOKS.find(([k]) => k === storedTheme) ?? LOOKS[0];

  const speak = (to: SupportedLang) => {
    if (to === lang) { langSheet.close(); return; }
    setLang(to);
    // Names of topics and quizzes came from the server in the old language, so everything is read again. Closing the sheet steps back
    // in history, and a step back cancels a reload already under way: the reload waits for it.
    let last = 0;
    const again = (wait: number) => { window.clearTimeout(last); last = window.setTimeout(() => window.location.reload(), wait); };
    window.addEventListener('popstate', () => again(60), { once: true });
    langSheet.close();
    again(900);
  };
  return (
    <>
      <ProfileMenu
        flush
        title={t('pf_prefs')}
        onSelect={(id) => (id === 'language' ? langSheet : lookSheet).open()}
        items={[
          { id: 'language', label: t('pf_language'), value: LANGUAGE_NAMES[lang], icon: <LanguageMark code={lang} size={38} /> },
          { id: 'look', label: t('pf_look'), value: t(look), icon: <LookIcon /> },
        ]}
      />
      <PickerSheet short id={langId} isOpen={langOpen} onClose={langSheet.close} historyRoute="profile-language" title={t('pf_language')} state="data" onRetry={() => {}}>
        {SUPPORTED_LANGUAGES.map((code) => (
          <PickerRow key={code} title={LANGUAGE_NAMES[code]} mark={<LanguageMark code={code} size={36} />} selected={code === lang} onClick={() => speak(code)} />
        ))}
      </PickerSheet>
      <PickerSheet short id={lookId} isOpen={lookOpen} onClose={lookSheet.close} historyRoute="profile-look" title={t('pf_look')} state="data" onRetry={() => {}}>
        {LOOKS.map(([key, words, Icon]) => (
          <PickerRow key={key} title={t(words)} mark={<span className={styles.mark}><Icon size={20} /></span>} selected={key === storedTheme} onClick={() => { setTheme(key); lookSheet.close(); }} />
        ))}
      </PickerSheet>
    </>
  );
}

/** Asked first, last on the page. */
export function SignOut() {
  const { t } = useLanguage();
  const ask = useDialog();
  const [leaving, setLeaving] = useState(false);
  const leave = async () => {
    setLeaving(true);
    // Caps a sign-out that hangs and removes the token by hand, so the session cannot bounce back to the app.
    await hardLocalSignOut();
    window.location.replace('/login');
  };
  return (
    <>
      <ProfileMenu flush label={t('sign_out')} onSelect={() => ask.open(<p className={styles.out}>{t('pf_out_body')}</p>)} items={[{ id: 1, label: t('sign_out'), icon: <LeaveIcon />, danger: true }]} />
      <ask.DialogViewer
        title={t('pf_out_title')}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', disabled: leaving, onClick: ask.close },
          { text: leaving ? '' : t('sign_out'), variant: 'danger', loading: leaving, onClick: () => void leave() },
        ]}
        showCancel={false}
        closeOnBackdrop={!leaving}
        layoutProp={{ ...dialogLayout, margin: '16px' }}
      />
    </>
  );
}
