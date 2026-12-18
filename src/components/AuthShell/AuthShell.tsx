'use client';

import Image from 'next/image';
import Link from 'next/link';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import CachedLottie from '@/components/CachedLottie';
import { ChevronLeftIcon } from '@/components/Icons/Icons';
import styles from './AuthShell.module.css';
import actions from '@/styles/actions.module.css';

/**
 * The frame of the sign-in and sign-up pages (ACADEMIX_PLAN Part VIII 5.4, pairs E3-E6), the same as
 * the app's AcademixAuthScaffold: a top bar (back when there is somewhere to go, the logo at the end)
 * over one column of content. On a wide page the Welcome page's green brand panel sits at the left.
 * The page scrolls inside itself, since the auth stacks hold a 100dvh, overflow-hidden frame.
 */
export default function AuthShell({
  children,
  onBack,
  showBack = true,
}: {
  children: React.ReactNode;
  onBack?: () => void;
  showBack?: boolean;
}) {
  const { theme } = useTheme();
  const { t } = useLanguage();

  return (
    <main className={styles.shell}>
      <div className={styles.layout}>
        <aside className={styles.art} aria-hidden="true">
          <CachedLottie id="welcome" src="/assets/lottie/welcome_lottie_1.json" className={styles.lottie} restoreProgress />
          <p className={styles.brandLine}>{t('com.len.win')}</p>
        </aside>
        <div className={styles.column}>
          <Header
            theme={theme === 'dark' ? 'dark' : 'light'}
            position="static"
            showBack={showBack && !!onBack}
            onBack={onBack}
            backIcon={<ChevronLeftIcon size={26} />}
            backAriaLabel={t('back')}
            rightContent={
              <Link href="/" className={styles.logo} aria-label="Academix">
                <Image src="/assets/image/academix-logo.png" alt="" width={36} height={36} priority />
              </Link>
            }
            classNames={{ root: styles.header, content: styles.headerContent, backButton: styles.back }}
          />
          <div className={styles.body}>{children}</div>
        </div>
      </div>
    </main>
  );
}

/** Title and one line under it, the auth pages' heading (28px/800 ink, 16px muted). */
export function AuthHeading({ title, subtitle }: { title: React.ReactNode; subtitle?: React.ReactNode }) {
  return (
    <div className={styles.heading}>
      <h1 className={styles.title}>{title}</h1>
      {subtitle && <p className={styles.lead}>{subtitle}</p>}
    </div>
  );
}

/** `classNames` for a `TextInput` from @academix-admin/forms in the auth look (12px box, accent focus). */
export function authFieldClasses(status: 'default' | 'valid' | 'error' = 'default') {
  return {
    root: styles.field,
    label: styles.fieldLabel,
    field: styles.fieldBox,
    input: styles.fieldInput,
    toggle: styles.fieldToggle,
    helper: status === 'error' ? styles.fieldError : status === 'valid' ? styles.fieldValid : styles.fieldHelper,
  };
}

/** The auth pages' buttons and small parts, so every page draws them the same way. */
export const authStyles = {
  primary: `${actions.primary} ${styles.fullWidth}`,
  linkButton: actions.link,
  divider: styles.divider,
  spinner: actions.spinner,
  footer: styles.footer,
  form: styles.form,
  end: styles.end,
};
