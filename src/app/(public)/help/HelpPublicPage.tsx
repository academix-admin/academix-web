'use client';

import { useEffect, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import Answer from '@/components/Help/Answer';
import HelpHome from '@/components/Help/HelpHome';
import HelpWrite from '@/components/Help/HelpWrite';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useAuthContext } from '@/providers/AuthProvider';
import type { HelpPublic } from '@/lib/help/help-rules';
import { useHelpPublic } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import help from '@/components/Help/Help.module.css';
import styles from './page.module.css';

/** Help for anyone, signed in or not: /help, /help/<answer>, /help/write. The app's own web view (`?req=`) shows it without a header. */
export default function HelpPublicPage({ first, slug, write = false }: { first: HelpPublic | null; slug?: string; write?: boolean }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { hasValidSession } = useAuthContext(), { userData } = useUserData();
  const router = useRouter(), q = useSearchParams(), inApp = q.has('req');
  const { data, failed, reload } = useHelpPublic(lang, lang === 'en' ? first : null);
  const [canBack, setCanBack] = useState(false);
  useEffect(() => setCanBack(window.history.length > 1), []);
  const shown = data ?? first, a = slug ? shown?.articles.find((x) => x.slug === slug) : undefined, me = hasValidSession ? userData : null;
  // In the app's web view the next page has no header of its own either.
  const go = (path: string, ask: Record<string, string> = {}) => { const s = new URLSearchParams({ ...(inApp && { req: q.get('req') ?? '' }), ...ask }).toString(); router.push(path + (s && `?${s}`)); };
  const article = (x: { slug: string }) => go(`/help/${x.slug}`), writeTo = (from: string, text?: string) => go('/help/write', { from, ...(text && { q: text }) });
  return (
    <main className={styles.main} data-bare={inApp}>
      {!inApp && <PinnedHeader title={t('help_text')} theme={theme} showBack={canBack || !!slug || write} onBack={() => (canBack ? router.back() : router.replace(slug || write ? '/help' : '/'))}
        rightContent={!hasValidSession && <Link href="/" className={styles.logo}><Image src="/assets/image/academix-logo.png" alt="Academix" width={40} height={40} priority /></Link>} />}
      {write ? <HelpWrite usersId={me?.usersId ?? null} place={q.get('from') || '/help'} text={q.get('q') ?? ''} articles={shown?.articles ?? []} onArticle={article} />
        : slug ? (a ? <Answer a={a} near={shown!.articles.filter((x) => x.topic === a.topic && x !== a).slice(0, 3)} onArticle={article} onWrite={() => writeTo(`/help/${a.slug}`)} />
          : <div className={help.none}><p>{t(shown ? 'hc_gone' : 'cf_load_failed')}</p>{shown ? <Link className={help.quiet} href="/help">{t('help_text')}</Link> : <button type="button" className={help.quiet} onClick={reload}>{t('try_again')}</button>}</div>)
        : <HelpHome data={shown} failed={failed} name={me?.usersNames?.trim().split(' ')[0]} all={q.has('all')} onAll={() => go('/help', { all: '1' })} onRetry={reload} onArticle={article} onWrite={(text) => writeTo('/help', text)} />}
    </main>
  );
}
