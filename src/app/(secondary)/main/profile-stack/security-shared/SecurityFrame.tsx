'use client';

import { Scaffold } from '@academix-admin/navigation-stack';
import { Header, type HeaderAction } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import styles from './security.module.css';

/**
 * The frame of the Security pages (ACADEMIX_PLAN 5.4b, 21 Dec): the profile stack's header over one
 * column. The steps (verify, code, new password, PIN) use the sign-in pages' parts (AuthHeading,
 * AuthPinField, choice cards, the password checklist) so changing a PIN looks like setting one. The
 * app's SecurityPage is the same.
 */
export default function SecurityFrame({
  title,
  onBack,
  busy = false,
  wide = false,
  actions,
  children,
}: {
  title: string;
  onBack: () => void;
  /** While true, a clear layer takes every tap, so nothing is sent twice. */
  busy?: boolean;
  /** The Security list is wider than a one-field step. */
  wide?: boolean;
  actions?: HeaderAction[];
  children: React.ReactNode;
}) {
  const { theme } = useTheme();
  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<Header title={title} theme={theme} onBack={onBack} position="static" backDisabled={busy} actions={actions} />}
    >
      {busy && <div className={styles.busyLayer} aria-hidden="true" />}
      <div className={wide ? styles.contentWide : styles.content} aria-busy={busy || undefined}>
        {children}
      </div>
    </Scaffold>
  );
}
