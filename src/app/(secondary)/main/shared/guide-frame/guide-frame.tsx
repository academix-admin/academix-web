'use client';

import type { ReactNode } from 'react';
import { Header } from '@academix-admin/header';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { useTheme } from '@/context/ThemeContext';
import styles from './guide-frame.module.css';

/**
 * A public page (How to play, About, Payout, Rates, Rewards, Rules) opened inside the signed-in app: the same page under the app's own bar.
 * The bar sits in the Scaffold, so it never covers the page. `page` names the browser tab and the back/forward entry.
 */
export default function GuideFrame({ page, title, children }: { page: string; title: string; children: ReactNode }) {
  const { theme } = useTheme();
  const nav = useNav();
  nav.title(page);
  return (
    <Scaffold bodyClassName={styles.body} appBar={<Header title={title} theme={theme} onBack={() => nav.pop()} position="static" />}>
      {children}
    </Scaffold>
  );
}
