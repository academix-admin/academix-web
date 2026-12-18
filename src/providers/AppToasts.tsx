'use client';

import { ToastProvider } from '@academix-admin/toast';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';

/**
 * The app's toasts (@academix-admin/toast), themed by the tokens (globals.css sets the --ax-toast-*
 * variables) and with a translated close label. One place, so every page's `useToast()` and
 * `useErrorDialog()` shows the same notice as the app's AcademixNoticeCard.
 */
export default function AppToasts({ children }: { children: React.ReactNode }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  return (
    <ToastProvider theme={theme === 'dark' ? 'dark' : 'light'} closeLabel={t('close_text')} label={t('notifications_label')}>
      {children}
    </ToastProvider>
  );
}
