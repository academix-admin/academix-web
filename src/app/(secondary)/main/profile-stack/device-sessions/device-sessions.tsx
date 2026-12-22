'use client';

import { RefreshIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useCallback, useRef, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { SessionManager } from '@/components/SessionManager';
import styles from './device-sessions.module.css';

export default function DeviceSessions() {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_device_sessions'));

  const refreshRef = useRef<(() => Promise<void>) | null>(null);
  const [isRefreshing, setIsRefreshing] = useState(false);

  const refreshData = useCallback(async () => {
    if (isRefreshing) return;
    setIsRefreshing(true);
    try { await refreshRef.current?.(); } finally { setIsRefreshing(false); }
  }, [isRefreshing]);

  return (
    <main className={`${applyTheme(styles, 'container')}`}>
      <Header
        title={t('devices_sessions')}
        theme={theme}
        onBack={() => nav.pop()}
        actions={[
          {
            icon: <RefreshIcon />,
            onClick: refreshData,
            loading: isRefreshing,
            ariaLabel: t('refresh') || 'Refresh',
          },
        ]}
      />
      <div className={styles.content}>
        <SessionManager onRegisterRefresh={(fn) => { refreshRef.current = fn; }} />
      </div>
    </main>
  );
}
