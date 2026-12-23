'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { shareService, shareDevice, sessionKind, ensureGuestSession, quizUrl, type MyShareQuiz } from '@/lib/share/share-service';
import { shareText } from '@/lib/share/share-rules';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import QuizCards, { toDraft, startCards, type CardQ } from '../QuizCards';
import styles from '../group/try.module.css';

/**
 * A quiz about yourself without an account (ACADEMIX_PLAN 5.4l item 1, owner 23 Dec 2026): your name, five
 * questions about you, the link for your WhatsApp status; friends play free and the leaderboard fills. The
 * first one is free to try on a temporary account; the next asks you to sign up, and what you made comes
 * with you (_try_02; kept 3 days otherwise).
 */

const IDEAS = ['share_prompt_1', 'share_prompt_2', 'share_prompt_3', 'share_prompt_4', 'share_prompt_5', 'share_prompt_6', 'share_prompt_7', 'share_prompt_8', 'share_prompt_9', 'share_prompt_10'];

export default function TryQuiz() {
  const { t } = useLanguage();
  const { theme } = useTheme();
  const [kind, setKind] = useState<'none' | 'guest' | 'account' | null>(null);
  const [mine, setMine] = useState<MyShareQuiz[]>([]);
  const [name, setName] = useState('');
  const [title, setTitle] = useState('');
  const [questions, setQuestions] = useState<CardQ[]>(startCards);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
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

  const publish = async () => {
    setProblem(null);
    const { draft, problem: p } = toDraft(title || t('share_default_title', { name: name.trim() || '…' }), questions);
    if (p) { setProblem(t(p)); return; }
    setBusy(true);
    if (kind === 'none' || kind === null) {
      const s = await ensureGuestSession();
      if (!s.ok) { setBusy(false); setProblem(t('sg_failed')); return; }
      setKind('guest');
    }
    const r = await shareService.create(draft, null);
    setBusy(false);
    if (!r.ok) { setProblem(t(r.error === 'share_sign_up_to_continue' ? 'tg_next_needs_account' : 'sg_failed')); return; }
    setJustMade({ code: r.data.code, title: draft.title });
    await keepTicket();
    const list = await shareService.myQuizzes();
    if (list.ok) setMine(list.data);
    setQuestions(startCards());
  };

  const copy = async (text: string) => {
    try { await navigator.clipboard.writeText(text); setCopied(true); window.setTimeout(() => setCopied(false), 1500); } catch { /* no clipboard */ }
  };

  const latest = justMade ? { ...justMade, plays: mine.find((q) => q.code === justMade.code)?.plays ?? 0 } : mine[0] ?? null;
  const usedFree = kind === 'guest' && (mine.length >= 1 || justMade !== null);

  return (
    <main className={styles.page} data-theme-mode={theme}>
      <header className={styles.top}>
        <Link href="/" className={styles.brand}>Academix</Link>
        {kind === 'account' ? <Link href="/main" className={styles.topLink}>{t('tg_open_app')}</Link> : <Link href="/login" className={styles.topLink}>{t('tg_log_in')}</Link>}
      </header>
      <section className={styles.hero}>
        <h1 className={styles.h1}>{t('tq_title')}</h1>
        <p className={styles.lead}>{t('tq_lead')}</p>
      </section>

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
          <Link href={`/q/${latest.code}`} className={styles.link2}>{t('tq_see_board', { n: String(latest.plays) })}</Link>
        </section>
      )}

      {usedFree ? (
        <section className={styles.card}>
          <p className={styles.madeTitle}>{t('tg_next_needs_account')}</p>
          <Link href="/signup" className={styles.primary} onClick={() => { void keepTicket(); }} style={{ display: 'grid', placeItems: 'center', textDecoration: 'none' }}>{t('tq_next_sign_up')}</Link>
        </section>
      ) : (
        <>
          <div className={styles.card}>
            <TextInput id="tq-name" name="tq-name" label={t('tq_name')} value={name}
              onChange={(v) => { setName(v); setTitle(v.trim() ? t('share_default_title', { name: v.trim() }) : ''); }}
              maxLength={30} classNames={authFieldClasses('default')} />
            <p className={styles.small}>{t('tg_no_account')}</p>
          </div>
          <QuizCards title={title} setTitle={setTitle} questions={questions} setQuestions={setQuestions} busy={busy} problem={problem}
            submitLabel={t('tg_publish')} onSubmit={() => void publish()} t={t} ideas={IDEAS.map((k) => t(k))} />
        </>
      )}
    </main>
  );
}
