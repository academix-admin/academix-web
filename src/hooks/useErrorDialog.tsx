'use client';

/**
 * A short error at the top of the screen (ACADEMIX_PLAN 5.4 shared pieces), the same notice as the
 * app's AcademixInvalidOverlay: it goes after 4 seconds, or with its close button. The name and API
 * are unchanged (it used to open a modal dialog with an OK button):
 *
 *   const { showError, close, errorDialogNode } = useErrorDialog();
 *   showError(t('invalid_login_credentials'));
 *   ...
 *   {errorDialogNode}
 *
 * The node renders into <body>, so where it sits in the page (even inside a <form>) does not matter.
 */
import { useCallback, useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { useLanguage } from '@/context/LanguageContext';
import Notice from '@/components/Notice/Notice';

const SHOWN_FOR_MS = 4000;

export function useErrorDialog(onDismiss?: () => void) {
  const { t } = useLanguage();
  const [notice, setNotice] = useState<{ message: string; id: number } | null>(null);

  const showError = useCallback((message: string | null | undefined) => {
    if (!message) return;
    setNotice({ message, id: Date.now() });
  }, []);

  const dismiss = useCallback(() => {
    setNotice(null);
    onDismiss?.();
  }, [onDismiss]);

  // Each new message gets its own 4 seconds.
  useEffect(() => {
    if (!notice) return;
    const timer = setTimeout(dismiss, SHOWN_FOR_MS);
    return () => clearTimeout(timer);
  }, [notice, dismiss]);

  const errorDialogNode =
    notice && typeof document !== 'undefined'
      ? createPortal(
          <Notice key={notice.id} message={notice.message} onClose={dismiss} closeLabel={t('close_text')} />,
          document.body,
        )
      : null;

  return { showError, close: dismiss, errorDialogNode };
}
