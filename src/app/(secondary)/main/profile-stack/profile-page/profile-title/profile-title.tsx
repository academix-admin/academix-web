'use client';

import { GlobeIcon, MoonIcon, SignOutIcon, SunIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useEffect, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './profile-title.module.css';
import { useLanguage, SUPPORTED_LANGUAGES, LANGUAGE_NAMES, SupportedLang } from '@/context/LanguageContext';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useUserData } from '@/lib/stacks/user-stack';
import { hardLocalSignOut } from '@/utils/checkers';
import { useDialog } from '@academix-admin/dialog-viewer';
import { SelectionViewer, useSelectionController } from "@academix-admin/selection-viewer";
import DialogCancel from '@/components/DialogCancel';
import { Header } from '@academix-admin/header';
import { dialogLayout } from '@/styles/dialog-layout';

interface LanguageOption {
  code: SupportedLang;
  name: string;
}

const LanguageItem = ({ onClick, text }: { onClick: () => void; text: string }) => {
  const { theme } = useTheme();
  return (
    <div
      className={styles.languageItem}
      onClick={onClick}
      role="button"
      tabIndex={0}
    >
      {text}
    </div>
  );
};

export default function ProfileTitle({ onStateChange }: ComponentStateProps) {
  const { theme, storedTheme, cycleTheme } = useTheme();
  const { t, lang, setLang } = useLanguage();
  const { userData } = useUserData();
  const signOutDialog = useDialog();
  const confirmDialog = useDialog();
  const [signingOut, setSigningOut] = useState(false);
  const [changingLanguage, setChangingLanguage] = useState(false);
  const [selectedLanguage, setSelectedLanguage] = useState<LanguageOption | null>(null);
  const [languageSelectId, languageSelectController, languageSelectIsOpen, languageSelectionState] = useSelectionController();

  const languages: LanguageOption[] = SUPPORTED_LANGUAGES
    .filter(code => code !== lang)
    .map(code => ({
      code,
      name: LANGUAGE_NAMES[code]
    }));

  useEffect(() => {
    onStateChange?.("data");
  }, [onStateChange]);

  const handleSignOut = async () => {
    signOutDialog.open(
      <div style={{ textAlign: 'center' }}>
        <p>{t('confirm_sign_out')}</p>
        {signingOut && (
          <div style={{ marginTop: '16px' }}>
            <div style={{ 
              display: 'inline-block',
              width: '24px',
              height: '24px',
              border: '3px solid #f3f3f3',
              borderTop: '3px solid #007AFF',
              borderRadius: '50%',
              animation: 'spin 1s linear infinite'
            }} />
          </div>
        )}
      </div>
    );
  };

  const confirmSignOut = async () => {
    setSigningOut(true);
    // hardLocalSignOut caps the (possibly-hanging) signOut AND force-removes the sb-* token so the
    // session can't linger and bounce us back to /main. Then hard-navigate to /login.
    await hardLocalSignOut();
    window.location.replace('/login');
  };

  const handleLanguageSwitch = () => {
    languageSelectController.setSelectionState("data");
    languageSelectController.open();
  };

  const handleLanguageSelect = (language: LanguageOption) => {
    setSelectedLanguage(language);
    languageSelectController.close();
    confirmDialog.open(
      <div style={{ textAlign: 'center' }}>
        <p>{t('confirm_language_switch')}</p>
        <p style={{ fontSize: '0.875rem', opacity: 0.7, marginTop: '8px' }}>
          {t('page_will_reload')}
        </p>
      </div>
    );
  };

  const confirmLanguageSwitch = async () => {
    if (!selectedLanguage) return;
    try {
      setChangingLanguage(true);
      setLang(selectedLanguage.code);
      window.location.reload();
    } catch (error) {
      console.error('Language switch error:', error);
      setChangingLanguage(false);
    }
  };

  return (
    <>
      <Header
        variant="title"
        theme={theme}
        title={t('profile_text')}
        actions={[
          {
            icon: <GlobeIcon />,
            onClick: handleLanguageSwitch,
            ariaLabel: t('switch_language'),
            title: t('switch_language'),
          },
          {
            icon: storedTheme === 'light' ? <MoonIcon /> : <SunIcon />,
            onClick: cycleTheme,
            ariaLabel: t('switch_theme'),
            title: t('switch_theme'),
          },
          {
            icon: <SignOutIcon />,
            onClick: handleSignOut,
            ariaLabel: t('sign_out'),
            title: t('sign_out'),
          },
        ]}
      />

      <signOutDialog.DialogViewer
        title={t('sign_out')}
        buttons={[
          {
            text: signingOut ? '' : t('yes_text'),
            variant: 'primary',
            loading: signingOut,
            onClick: async () => {
              await confirmSignOut();
            }
          },
          {
            text: t('no_text'),
            variant: 'secondary',
            disabled: signingOut,
            onClick: () => signOutDialog.close()
          }
        ]}
        showCancel={false}
        closeOnBackdrop={!signingOut}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />

      <SelectionViewer
        historyRoute="profile-language"
        id={languageSelectId}
        isOpen={languageSelectIsOpen}
        onClose={languageSelectController.close}
        titleProp={{
          text: t('language'),
          textColor: theme === 'light' ? "#000" : "#fff"
        }}
        cancelButton={{
          position: "right",
          onClick: languageSelectController.close,
          view: <DialogCancel />
        }}
        layoutProp={{
          gapBetweenHandleAndTitle: "16px",
          gapBetweenTitleAndSearch: "8px",
          gapBetweenSearchAndContent: "16px",
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
        }}
        childrenDirection="vertical"
        snapPoints={[0, 1]}
        initialSnap={1}
        minHeight="40dvh"
        maxHeight="60dvh"
        closeThreshold={0.2}
        selectionState={languageSelectionState}
        zIndex={1000}
      >
        {languages.map((language) => (
          <LanguageItem
            key={language.code}
            onClick={() => handleLanguageSelect(language)}
            text={language.name}
          />
        ))}
      </SelectionViewer>

      <confirmDialog.DialogViewer
        historyRoute="profile-language-confirm"
        title={t('switch_language')}
        buttons={[
          {
            text: changingLanguage ? '' : t('yes_text'),
            variant: 'primary',
            loading: changingLanguage,
            onClick: async () => {
              await confirmLanguageSwitch();
            }
          },
          {
            text: t('no_text'),
            variant: 'secondary',
            disabled: changingLanguage,
            onClick: () => confirmDialog.close()
          }
        ]}
        showCancel={false}
        closeOnBackdrop={!changingLanguage}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </>
  );
}