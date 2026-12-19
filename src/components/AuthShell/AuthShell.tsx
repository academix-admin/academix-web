'use client';

import Image from 'next/image';
import Link from 'next/link';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import CachedLottie from '@/components/CachedLottie';
import { CheckCircleIcon, ChevronLeftIcon, CircleIcon } from '@/components/Icons/Icons';
import { passwordRules } from '@/utils/password-rules';
import styles from './AuthShell.module.css';
import actions from '@/styles/actions.module.css';

/**
 * The frame of the sign-in and sign-up pages (ACADEMIX_PLAN Part VIII 5.4, pairs E3-E6), the same as
 * the app's AcademixAuthScaffold: a top bar (back when there is somewhere to go, the logo at the end)
 * over one column of content. On a wide page the Welcome page's green brand panel sits at the left.
 * The top bar stays put and only the content under it scrolls (no rubber-band), so the bar never
 * scrolls away or drags down; the auth stacks hold a 100dvh, overflow-hidden frame.
 */
export default function AuthShell({
  children,
  onBack,
  showBack = true,
  busy = false,
}: {
  children: React.ReactNode;
  onBack?: () => void;
  showBack?: boolean;
  /** While true, a clear layer takes every tap, so nothing is sent twice. */
  busy?: boolean;
}) {
  const { theme } = useTheme();
  const { t } = useLanguage();

  return (
    <main className={styles.shell} aria-busy={busy || undefined}>
      {busy && <div className={styles.busyLayer} aria-hidden="true" />}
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
            backDisabled={busy}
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
          <div className={styles.body}>
            <div className={styles.bodyInner}>{children}</div>
          </div>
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
    prefix: styles.fieldPrefix,
    helper: status === 'error' ? styles.fieldError : status === 'valid' ? styles.fieldValid : styles.fieldHelper,
  };
}

/** `classNames` for a `SelectField` from @academix-admin/forms in the auth look (a field-shaped button). */
export const authSelectClasses = {
  root: styles.field,
  label: styles.fieldLabel,
  description: styles.fieldDescription,
  control: styles.select,
  trailing: styles.selectChevron,
};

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

/**
 * The new-password rules as a checklist that fills in while the person types (a met rule turns into
 * an accent check; nothing turns red mid-typing). The rules are `password-rules.ts`; the app's
 * AcademixPasswordChecklist is the same list.
 */
export function AuthPasswordChecklist({ password, minLength }: { password: string; minLength: number }) {
  const { t } = useLanguage();
  const rules = passwordRules(password, minLength);
  const items: [boolean, string][] = [
    [rules.hasMinLength, t('rule_length', { n: String(minLength) })],
    [rules.hasUppercase, t('rule_upper')],
    [rules.hasLowercase, t('rule_lower')],
    [rules.hasNumber, t('rule_number')],
    [rules.hasSpecialChar, t('rule_symbol')],
  ];
  return (
    <ul className={styles.checklist} aria-label={t('rules_title')}>
      {items.map(([met, text]) => (
        <li key={text} className={met ? styles.ruleMet : styles.rule}>
          {met ? <CheckCircleIcon size={18} /> : <CircleIcon size={18} />}
          <span>{text}</span>
          <span className={styles.srOnly}>{met ? t('rule_met') : t('rule_not_met')}</span>
        </li>
      ))}
    </ul>
  );
}

/** `classNames` for a RadioGroup from @academix-admin/forms drawn as selectable cards. */
export const authChoiceClasses = {
  group: styles.choices,
  item: styles.choice,
  itemSelected: styles.choiceSelected,
  input: styles.choiceInput,
  content: styles.choiceContent,
  text: styles.choiceText,
};

/** One card's content: an icon, a title and a line under it (an address, a number). */
export function AuthChoiceLabel({ icon, title, detail }: { icon: React.ReactNode; title: React.ReactNode; detail?: React.ReactNode }) {
  return (
    <span className={styles.choiceLabel}>
      <span className={styles.choiceIcon} aria-hidden="true">{icon}</span>
      <span className={styles.choiceWords}>
        <span className={styles.choiceTitle}>{title}</span>
        {detail && <span className={styles.choiceDetail}>{detail}</span>}
      </span>
    </span>
  );
}

/**
 * "Step 2 of 7" and a bar, above a multi-step flow's heading (sign-up). The app's
 * AcademixStepProgress is the same.
 */
export function AuthStepProgress({ step, total }: { step: number; total: number }) {
  const { t } = useLanguage();
  const label = t('signup_step', { current: String(step), total: String(total) });
  return (
    <div className={styles.progress}>
      <p className={styles.progressLabel}>{label}</p>
      <div
        className={styles.progressBar}
        role="progressbar"
        aria-label={label}
        aria-valuemin={1}
        aria-valuemax={total}
        aria-valuenow={step}
      >
        <span className={styles.progressFill} style={{ width: `${(step / total) * 100}%` }} />
      </div>
    </div>
  );
}
