'use client';

import { useEffect, useState, useRef, useCallback, useMemo } from 'react';
import CachedSuspense from '@/components/CachedSuspense';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './rules-page.module.css';
import { useNav } from "@academix-admin/navigation-stack";
import { capitalize } from '@/utils/textUtils';
import Rules from '@/app/(public)/rules/page';
import { Header } from '@academix-admin/header';
import { resolvedParams } from '@/utils/resolved-params';



export default function RulesPage() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_rules'));

  const goBack = async () => {
    await nav.pop();
  };

  return (
    <main className={`${applyTheme(styles, 'container')}`}>


      <Header title={t('rules_text')} theme={theme} onBack={goBack} />

      <CachedSuspense cached={true}>
        <Rules searchParams={resolvedParams({ req: 'profile' })} />
      </CachedSuspense>
    </main>
  );
}