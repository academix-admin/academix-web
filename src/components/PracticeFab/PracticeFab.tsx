'use client';

import { useEffect, useState } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useLanguage } from '@/context/LanguageContext';
import styles from './PracticeFab.module.css';

/**
 * "Play free" floating on the public pages and the landing page (ACADEMIX_PLAN 5.4g item 8, owner
 * 22 Dec: "so people just hop into practising, and we hook them to sign up"). One tap to /play, the quiz feed with no
 * account (26 Dec); practice by topic is one tap further. Not on /practise or /play themselves, nor on a shared quiz (/play/<code>), which has its own Play; Help is for asking.
 */
export default function PracticeFab() {
  const { t } = useLanguage();
  const router = useRouter();
  const path = usePathname() ?? '';
  // Hidden until we know: the Flutter app shows these pages in a web view (`?req=`, then its
  // own bridge on every page after) and has its own Play.
  const [inApp, setInApp] = useState(true);
  useEffect(() => { setInApp('flutter_inappwebview' in window || new URLSearchParams(window.location.search).has('req')); }, [path]);
  if (inApp || path.startsWith('/practise') || path.startsWith('/play') || path.startsWith('/try') || path.startsWith('/story') || path.startsWith('/games') || path.startsWith('/consent') || path.startsWith('/tonight') || path.startsWith('/help')) return null;
  // The spacer: a page's last line ends above the button, never under it.
  return (
    <><FloatingActionSpacer /><FloatingAction
      label={t('pp_fab')}
      onClick={() => router.push('/play')}
      className={styles.fab}
      icon={
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" aria-hidden="true">
          <path d="M8 5.5v13l10-6.5-10-6.5Z" fill="currentColor" />
        </svg>
      }
    /></>
  );
}
