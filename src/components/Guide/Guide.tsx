'use client';

import { use, useEffect, useState, type ReactNode } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import PlacePicture from '@/components/PlacePicture/PlacePicture';
import type { Place } from '@/lib/place-pictures';
import { useAuthContext } from '@/providers/AuthProvider';
import styles from './Guide.module.css';

export type GuideParams = { col: string | null; lan: string | null; req: string | null; to: string | null; challengeId: string | null };
export type GuideSection = {
  id: string;
  /** Its short name in the list of contents. */
  nav: string;
  title: string; line?: string; points?: string[];
  /** A picture, a table or a tool under the words. */
  body?: ReactNode;
  icon?: ReactNode;
};

/**
 * How a public page is being shown (owner, 28 Dec 2026): on its own with a header, inside the signed-in app or a sheet (`req` names where),
 * or in the Flutter app's web view, whose language and colours (`lan`, `col`) the providers follow (first-paint.ts).
 */
export function useGuide(searchParams: Promise<Partial<GuideParams>>) {
  const given = use(searchParams), query = useSearchParams();
  const { lang } = useLanguage();
  const read = (k: keyof GuideParams) => query.get(k) ?? given[k] ?? null;
  const req = given.req ?? read('req');
  return { lang, req, to: read('to'), challengeId: given.challengeId ?? read('challengeId') };
}
export type GuideView = ReturnType<typeof useGuide>;

/** The one frame of the public pages: a moving picture with what the page is about, its contents, then the page. */
export default function Guide({ view, title, line, place, action, sections, numbered = false, header, children }: {
  view: GuideView;
  title: string; line: string; place: Place;
  /** The one thing to do next, for a visitor. */
  action?: { label: string; href: string };
  sections?: GuideSection[]; numbered?: boolean;
  /** The name on the bar, when the page stands on its own. */
  header: string;
  children?: ReactNode;
}) {
  const { theme } = useTheme(), { t } = useLanguage(), { hasValidSession } = useAuthContext(), router = useRouter();
  const [canGoBack, setCanGoBack] = useState(false);
  const alone = !view.req, landing = view.req === 'landing';
  useEffect(() => { setCanGoBack(window.history.length > 1); }, []);
  const jump = (id: string, smooth = true) => document.getElementById(id)?.scrollIntoView({ behavior: smooth ? 'smooth' : 'auto', block: 'start' });
  useEffect(() => {
    const id = view.to || (alone ? window.location.hash.slice(1) : '');
    if (id) requestAnimationFrame(() => requestAnimationFrame(() => jump(id, false)));
  }, [view.to, alone]);
  const Title = landing ? 'h2' : 'h1';

  return (
    <main className={alone ? `${styles.page} ${styles.alone}` : styles.page}>
      {alone && (
        <PinnedHeader
          title={header} theme={theme}
          showBack={canGoBack || hasValidSession}
          onBack={() => (hasValidSession || window.history.length <= 1 ? router.replace('/main') : router.back())}
          rightContent={!hasValidSession && <Link className={styles.logo} href="/"><Image src="/assets/image/academix-logo.png" alt="Academix" width={36} height={36} priority /></Link>}
        />
      )}
      <div className={styles.inner}>
        <div className={styles.lead}>
          <article className={styles.card}>
            <div className={styles.picture} aria-hidden="true"><PlacePicture place={place} eager /></div>
            <Title>{title}</Title>
            <p>{line}</p>
            {action && !hasValidSession && view.req !== 'ios' && view.req !== 'android' && <Link href={action.href}>{action.label}</Link>}
          </article>
          {!landing && sections && sections.length > 2 && (
            <nav className={styles.contents} aria-label={t('guide_contents', {}, view.lang)}>
              {sections.map((s, i) => <button key={s.id} type="button" onClick={() => jump(s.id)}>{numbered && <b aria-hidden="true">{i + 1}</b>}{s.nav}</button>)}
            </nav>
          )}
        </div>
        <div className={styles.rest}>
          {(place === 'guide_payout' || place === 'guide_rates' || place === 'guide_rewards') && <div className={styles.soon}><PaidSoon /></div>}
          {sections?.map((s, i) => (
            <section key={s.id} id={s.id} aria-labelledby={`${s.id}-t`} className={styles.section}>
              <span className={styles.tile} aria-hidden="true">{numbered ? i + 1 : s.icon}</span>
              <div className={styles.words}>
                <h2 id={`${s.id}-t`}>{s.title}</h2>
                {s.line && <p>{s.line}</p>}
                {s.points && <ul>{s.points.map((p) => <li key={p}>{p}</li>)}</ul>}
                {s.body}
              </div>
            </section>
          ))}
          {children}
        </div>
      </div>
    </main>
  );
}

/** Two columns of words: what, and how much. */
export const GuideTable = ({ rows, note }: { rows: [string, string][]; note?: string }) => (
  <>
    <dl className={styles.table}>{rows.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
    {note && <p className={styles.note}>{note}</p>}
  </>
);
