'use client';

import { useResizeToAvoidKeyboard } from '@academix-admin/navigation-stack';
import styles from './KeyboardSafeFrame.module.css';

/**
 * The frame of a full-screen flow outside the app shell (the login and sign-up stacks): the same
 * keyboard handling the shell gets from app-shell (USAGE_PATTERN, navigation-stack "Keyboard-safe
 * shell"). The frame follows the visible viewport, and the document cannot scroll while it is
 * mounted, so when the keyboard opens the page shrinks above it and the top bar stays put. The
 * root `ViewportInsetsProvider` (with `revealFocusedField`) publishes the sizes and scrolls the
 * field being typed in clear of the keyboard.
 */
export default function KeyboardSafeFrame({ children }: { children: React.ReactNode }) {
  useResizeToAvoidKeyboard({ enabled: true });
  return <div className={styles.frame}>{children}</div>;
}
