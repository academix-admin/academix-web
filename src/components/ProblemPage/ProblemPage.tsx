'use client';

import Image from 'next/image';
import { useEffect, useState } from 'react';
import Link from 'next/link';
import { placeOf } from '@/lib/report-error';
import { useLanguage } from '@/context/LanguageContext';
import styles from './ProblemPage.module.css';

/** A page that is not there, or one that broke: what happened, and the way on. */
export default function ProblemPage({ kind, onRetry }: { kind: 'missing' | 'broken'; onRetry?: () => void }) {
  const { t } = useLanguage();
  const [from, setFrom] = useState('');
  useEffect(() => setFrom(placeOf(window.location.pathname)), []);
  return (
    <main className={styles.page}>
      <div className={styles.inner}>
        <Image src="/assets/image/academix-logo.png" alt="Academix" width={56} height={56} priority />
        <h1 className={styles.title}>{t(`pb_${kind}_title`)}</h1>
        <p className={styles.body}>{t(`pb_${kind}_body`)}</p>
        {onRetry && <button type="button" className={styles.primary} onClick={onRetry}>{t('try_again')}</button>}
        <Link className={onRetry ? styles.second : styles.primary} href="/">{t('pb_home')}</Link>
        {/* A plain link: the page that broke may have taken the app's own navigation with it. */}
        <a className={styles.second} href={`/help/write?from=${encodeURIComponent(from)}`}>{t('hc_write')}</a>
      </div>
    </main>
  );
}
