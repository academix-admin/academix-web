'use client';

import { useEffect, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { shareService, shareDevice, sessionKind, ensureGuestSession, quizUrl, type MyShareQuiz } from '@/lib/share/share-service';
import { shareText } from '@/lib/share/share-rules';
import QuizCards from '../QuizCards';
import styles from '../group/try.module.css';

/**
 * A quiz about yourself without an account (ACADEMIX_PLAN 5.4l item 1, owner 23 Dec 2026): your name, five
 * questions about you, the link for your WhatsApp status; friends play free and the leaderboard fills. The
 * first one is free to try on a temporary account; the next asks you to sign up, and what you made comes
 * with you (_try_02; kept 3 days otherwise).
 */

export default function TryQuiz() {
  const { t } = useLanguage();
  const { theme } = useTheme();
  const [kind, setKind] = useState<'none' | 'guest' | 'account' | null>(null);
  const [mine, setMine] = useState<MyShareQuiz[]>([]);
  const [copied, setCopied] = useState(false);
  const [justMade, setJustMade] = useState<{ code: string; title: string } | null>(null);

  useEffect(() => {
    void (async () => {
      const k = await sessionKind();
      setKind(k);
      if (k === 'none') return;
      const r = await shareService.myQuizzes();
      if (r.ok) setMine(r.data);
    })();
  }, []);

  const keepTicket = async () => {
    const tk = await shareService.claimTicket();
    if (tk.ok) shareDevice.saveTicket(tk.data.ticket);
  };

  const ready = async () => {
    if (kind === 'none' || kind === null) {
      const s = await ensureGuestSession();
      if (!s.ok) return s.error;
      setKind('guest');
    }
    return null;
  };
  const made = async (quiz: { code: string; title: string }) => {
    setJustMade(quiz);
    window.scrollTo({ top: 0 });
    await keepTicket();
    const list = await shareService.myQuizzes();
    if (list.ok) setMine(list.data);
  };

  const copy = async (text: string) => {
    try { await navigator.clipboard.writeText(text); setCopied(true); window.setTimeout(() => setCopied(false), 1500); } catch { /* no clipboard */ }
  };

  const latest = justMade ? { ...justMade, plays: mine.find((q) => q.code === justMade.code)?.plays ?? 0 } : mine[0] ?? null;
  const usedFree = kind === 'guest' && (mine.length >= 1 || justMade !== null);

  const hero = (
    <section className={styles.hero}>
      <h1 className={styles.h1}>{t('tq_title')}</h1>
      <p className={styles.lead}>{t('tq_lead')} {t('tg_no_account')}</p>
    </section>
  );

  return (
    <main className={styles.page} data-theme-mode={theme}>
      <header className={styles.top}>
        <Link href="/" className={styles.brand}><Image src="/assets/image/academix-logo.png" alt="" width={36} height={36} />Academix</Link>
        {kind === 'account' ? <Link href="/main" className={styles.topLink}>{t('tg_open_app')}</Link> : <Link href="/login" className={styles.topLink}>{t('tg_log_in')}</Link>}
      </header>
      {(latest || usedFree) && hero}

      {kind === 'guest' && (
        <div className={styles.banner} role="status">
          <span>{t('tg_banner')}</span>
          <Link href="/signup" className={styles.bannerAction} onClick={() => { void keepTicket(); }}>{t('tg_sign_up')}</Link>
        </div>
      )}

      {latest && (
        <section className={styles.made} aria-live="polite">
          <p className={styles.madeTitle}>{t('tq_ready', { title: latest.title })}</p>
          <p className={styles.link}>{quizUrl(latest.code)}</p>
          <div className={styles.row2}>
            <button type="button" className={styles.primary} onClick={() => void copy(quizUrl(latest.code))}>{copied ? t('share_copied') : t('share_copy_link')}</button>
            <a className={styles.secondary} href={`https://wa.me/?text=${encodeURIComponent(shareText(latest.title, quizUrl(latest.code)))}`} target="_blank" rel="noopener noreferrer">{t('share_whatsapp')}</a>
          </div>
          <Link href={`/play/${latest.code}`} className={styles.link2}>{t('tq_see_board', { n: String(latest.plays) })}</Link>
        </section>
      )}

      {usedFree ? (
        <section className={styles.card}>
          <p className={styles.madeTitle}>{t('tg_next_needs_account')}</p>
          <Link href="/signup" className={styles.primary} onClick={() => { void keepTicket(); }} style={{ display: 'grid', placeItems: 'center', textDecoration: 'none' }}>{t('tq_next_sign_up')}</Link>
        </section>
      ) : (
        <QuizCards about title={t('share_default_title_plain')} ready={ready} onMade={(q) => void made(q)} intro={latest ? undefined : hero} />
      )}
    </main>
  );
}
