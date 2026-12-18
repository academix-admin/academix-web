'use client';

/**
 * A short error at the top of the screen (ACADEMIX_PLAN 5.4), shown through @academix-admin/toast,
 * the same notice as the app's AcademixInvalidOverlay. The name and API are unchanged (it was once a
 * modal dialog), so callers keep:
 *
 *   const { showError, close, errorDialogNode } = useErrorDialog();
 *   showError(t('invalid_login_credentials'));
 *   ...
 *   {errorDialogNode}   // renders nothing now; the toast draws itself
 *
 * Every error uses one id, so a new error replaces the one showing instead of stacking.
 */
import { useCallback } from 'react';
import { useToast } from '@academix-admin/toast';

const ERROR_ID = 'academix-error';

export function useErrorDialog(onDismiss?: () => void) {
  const toast = useToast();

  const showError = useCallback(
    (message: string | null | undefined) => {
      if (!message) return;
      toast.show({ id: ERROR_ID, tone: 'error', message, onDismiss });
    },
    [toast, onDismiss],
  );

  const close = useCallback(() => toast.dismiss(ERROR_ID), [toast]);

  return { showError, close, errorDialogNode: null };
}
