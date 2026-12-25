'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import Image from 'next/image';
import { Avatar } from '@academix-admin/avatar';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useAuthContext } from '@/providers/AuthProvider';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import type { Tonight } from './read-tonight';
import styles from './tonight.module.css';

/**
 * What a friend sees from "Join me at 8pm": who asked, tonight's topic and time in their own clock, what it costs
 * and how many are in; one button in. With no game to show, it still leads to something to play now.
 */
export default function TonightInvite({ games }: { games: Record<'en' | 'fr', Tonight | null> }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { hasValidSession } = useAuthContext();
  // The clock is the reader's, so times are only drawn in the browser.
  const [now, setNow] = useState<number | null>(null);
  useEffect(() => { setNow(Date.now()); const id = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(id); }, []);

  const g = games[lang === 'fr' ? 'fr' : 'en'];
  const on = !!g && g.status === 'Games.ok' && !g.started && !!g.starts_at && (now === null || new Date(g.starts_at).getTime() > now);
  const start = on ? new Date(g!.starts_at!) : null;
  const left = start && now !== null ? Math.max(0, start.getTime() - now) : null;
  const today = start && now !== null && new Date(now).toDateString() === start.toDateString();
  const time = start?.toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' }) ?? '';

  return (
    <main className={styles.page}>
      <PinnedHeader title={t('ti_title')} theme={theme as 'light' | 'dark'} showBack
        onBack={() => (window.history.length > 1 ? router.back() : router.replace(hasValidSession ? '/main' : '/'))}
        rightContent={!hasValidSession && <Link className={styles.logo} href="/"><Image src="/assets/image/academix-logo.png" alt="Academix" width={36} height={36} priority /></Link>} />
      <div className={styles.inner}>
        {g?.from && <p className={styles.from}><Avatar src={g.from.image} name={g.from.name} size={44} alt="" /><span>{t(on ? 'ti_from' : 'ti_from_none', { name: g.from.name })}</span></p>}
        {on ? (
          <>
            <h1 className={styles.topic}>{g!.topic}</h1>
            <p className={styles.when} suppressHydrationWarning>
              {now === null ? '\u00a0' : <><strong>{t(today ? 'tn_today' : 'tn_tomorrow', { time })}</strong> {left! > 0 ? t('tn_starts_in', { h: String(Math.floor(left! / 3_600_000)), m: String(Math.floor((left! % 3_600_000) / 60_000)) }) : t('tn_starting')}</>}
            </p>
            <dl className={styles.facts}>
              <div><dt>{t('ti_entry')}</dt><dd><CurrencySymbol size={15} /> {Number(g!.price ?? 0).toLocaleString(lang)}</dd></div>
              <div><dt>{t('ti_questions')}</dt><dd>{g!.questions}</dd></div>
              <div><dt>{t('ti_joined')}</dt><dd>{Number(g!.players ?? 0).toLocaleString(lang)}</dd></div>
            </dl>
            <p className={styles.note}>{t('tn_rule', { min: String(g!.min_players ?? 6) })}</p>
            <Link className={styles.primary} href={hasValidSession ? '/main' : '/signup'}>{t(hasValidSession ? 'ti_open' : 'ti_join')}</Link>
            {!hasValidSession && <Link className={styles.second} href="/login">{t('ti_have_account')}</Link>}
          </>
        ) : (
          <>
            <h1 className={styles.topic}>{t('ti_none_title')}</h1>
            <p className={styles.note}>{t('ti_none_body')}</p>
            <Link className={styles.primary} href="/practise">{t('ti_practise')}</Link>
            <Link className={styles.second} href={hasValidSession ? '/main' : '/signup'}>{t(hasValidSession ? 'ti_open' : 'sign_up')}</Link>
          </>
        )}
      </div>
    </main>
  );
}
