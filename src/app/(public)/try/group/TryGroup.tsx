'use client';

import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { shareService, shareDevice, sessionKind, ensureGuestSession, quizUrl, type ShareGroup } from '@/lib/share/share-service';
import QuizCards, { toDraft, startCards, type CardQ } from '../QuizCards';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './try.module.css';

/**
 * Groups without an account (owner, 23 Dec 2026: "share a teacher the group feature, clicks, uses straight
 * away"). Opened from a shared link: name a group, write the first quiz, share its link; students play
 * without signing up; the leaderboard fills. It runs on a temporary account made at the first tap. Signing
 * up within 3 days keeps the group, its quizzes and scores (the device's claim ticket moves them); after
 * that, what was made is deleted (_try_01).
 */


export default function TryGroup() {
  const { t } = useLanguage();
  const { theme } = useTheme();
  const [kind, setKind] = useState<'none' | 'guest' | 'account' | null>(null);
  const [group, setGroup] = useState<ShareGroup | null>(null);
  const [name, setName] = useState('');
  const [title, setTitle] = useState('');
  const [questions, setQuestions] = useState<CardQ[]>(startCards);
  const [making, setMaking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [made, setMade] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);

  const loadGroup = useCallback(async (id: string) => {
    const r = await shareService.group(id);
    if (r.ok && r.data.status === 'Group.ok') setGroup(r.data);
  }, []);

  // A returning visitor (same browser) sees the group they made.
  useEffect(() => {
    void (async () => {
      const k = await sessionKind();
      setKind(k);
      if (k === 'none') return;
      const r = await shareService.myGroups();
      const mine = r.ok ? r.data.groups.find((g) => g.mine) : undefined;
      if (mine) await loadGroup(mine.group_id);
    })();
  }, [loadGroup]);

  const keepTicket = async () => {
    const tk = await shareService.claimTicket();
    if (tk.ok) shareDevice.saveTicket(tk.data.ticket);
  };

  const create = async () => {
    setProblem(null);
    if (name.trim().length < 3) { setProblem(t('sg_name_length')); return; }
    setBusy(true);
    if (kind === 'none' || kind === null) {
      const s = await ensureGuestSession();
      if (!s.ok) { setBusy(false); setProblem(t('sg_failed')); return; }
      setKind('guest');
    }
    const r = await shareService.groupCreate(name.trim());
    setBusy(false);
    if (r.ok && r.data.status === 'Group.created' && r.data.group_id) {
      await keepTicket();
      await loadGroup(r.data.group_id);
      setTitle(t('sg_default_title'));
      setMaking(true);
      return;
    }
    setProblem(t(r.ok && (r.data.status === 'Group.sign_up_to_continue' || r.data.status === 'Group.limit') ? 'tg_next_needs_account' : 'sg_failed'));
  };

  const publish = async () => {
    if (!group) return;
    setProblem(null);
    const { draft, problem: p } = toDraft(title, questions);
    if (p) { setProblem(t(p)); return; }
    setBusy(true);
    const r = await shareService.create(draft, group.group_id);
    setBusy(false);
    if (!r.ok) { setProblem(t(r.error === 'share_sign_up_to_continue' || r.error === 'share_quiz_limit' ? 'tg_next_needs_account' : 'sg_failed')); return; }
    await keepTicket();
    setMade(r.data.code);
    setMaking(false);
    setQuestions(startCards());
    await loadGroup(group.group_id);
  };

  const copy = async (text: string) => {
    try { await navigator.clipboard.writeText(text); setCopied(true); window.setTimeout(() => setCopied(false), 1500); } catch { /* no clipboard */ }
  };

  return (
    <main className={styles.page} data-theme-mode={theme}>
      <header className={styles.top}>
        <Link href="/" className={styles.brand}>Academix</Link>
        {kind === 'account' ? <Link href="/main" className={styles.topLink}>{t('tg_open_app')}</Link> : <Link href="/login" className={styles.topLink}>{t('tg_log_in')}</Link>}
      </header>

      <section className={styles.hero}>
        <h1 className={styles.h1}>{t('tg_title')}</h1>
        <p className={styles.lead}>{t('tg_lead')}</p>
      </section>

      {kind === 'guest' && (
        <div className={styles.banner} role="status">
          <span>{group ? t('tg_banner_named', { name: group.name }) : t('tg_banner')}</span>
          <Link href="/signup" className={styles.bannerAction} onClick={() => { void keepTicket(); }}>{t('tg_sign_up')}</Link>
        </div>
      )}

      {!group ? (
        <form className={styles.card} onSubmit={(e) => { e.preventDefault(); void create(); }}>
          <TextInput id="tg-name" name="tg-name" label={t('tg_name_label')} hint={t('sg_new_hint')} value={name} onChange={setName} maxLength={60}
            classNames={authFieldClasses('default')}
            suffix={<button type="submit" className={styles.inline} disabled={busy}>{busy ? t('sg_creating') : t('sg_create')}</button>} />
          <p className={styles.small}>{t('tg_no_account')}</p>
          {problem && <p className={styles.problem} role="alert">{problem}</p>}
        </form>
      ) : (
        <>
          <section className={styles.card}>
            <span className={styles.groupName}>{group.name}</span>
            <span className={styles.meta}>{group.members === 1 ? t('sg_members_one') : t('sg_members', { n: String(group.members) })}</span>
            {group.code && (
              <div className={styles.codeRow}>
                <span><span className={styles.meta}>{t('sg_code_label')}</span><span className={styles.code}>{group.code}</span></span>
              </div>
            )}
            {/* Owner, 23 Dec: the first use is free; the next one is sign-up (everything made comes along). */}
            {!making && (kind === 'guest' && group.quizzes.length >= 1 ? (
              <Link href="/signup" className={styles.primary} onClick={() => { void keepTicket(); }} style={{ display: 'grid', placeItems: 'center', textDecoration: 'none' }}>{t('tg_next_sign_up')}</Link>
            ) : (
              <button type="button" className={styles.primary} onClick={() => { setMaking(true); setMade(null); if (!title) setTitle(t('sg_default_title')); }}>{t('sg_make_quiz')}</button>
            ))}
          </section>

          {made && (
            <section className={styles.made} aria-live="polite">
              <p className={styles.madeTitle}>{t('tg_made')}</p>
              <p className={styles.link}>{quizUrl(made)}</p>
              <div className={styles.row2}>
                <button type="button" className={styles.primary} onClick={() => void copy(quizUrl(made))}>{copied ? t('share_copied') : t('share_copy_link')}</button>
                <a className={styles.secondary} href={`https://wa.me/?text=${encodeURIComponent(`${title || t('sg_default_title')}: ${quizUrl(made)}`)}`} target="_blank" rel="noopener noreferrer">{t('share_whatsapp')}</a>
              </div>
            </section>
          )}

          {making && (
            <QuizCards title={title} setTitle={setTitle} questions={questions} setQuestions={setQuestions} busy={busy} problem={problem}
              submitLabel={t('tg_publish')} onSubmit={() => void publish()} t={t} />
          )}

          {group.quizzes.length > 0 && (
            <section className={styles.section}>
              <h2 className={styles.h2}>{t('sg_quizzes_title')}</h2>
              <ul className={styles.list}>
                {group.quizzes.slice(0, 5).map((q) => (
                  <li key={q.quiz_id} className={styles.row}>
                    <span className={styles.words}><span className={styles.rowTitle}>{q.title}</span><span className={styles.meta}>{q.plays === 1 ? t('sg_plays_one') : t('sg_plays', { n: String(q.plays) })}</span></span>
                    <button type="button" className={styles.quiet} onClick={() => void copy(quizUrl(q.code))}>{t('share_copy_link')}</button>
                  </li>
                ))}
              </ul>
            </section>
          )}
          <section className={styles.section}>
            <h2 className={styles.h2}>{t('sg_board')}</h2>
            {group.leaderboard.length === 0 ? <p className={styles.meta}>{t('sg_board_empty')}</p> : (
              <ol className={styles.list}>
                {group.leaderboard.slice(0, 10).map((r) => (
                  <li key={`${r.rank}-${r.name}`} className={styles.row}>
                    <span className={styles.rank}>{r.rank}</span>
                    <span className={styles.words}><span className={styles.rowTitle}>{r.name}</span></span>
                    <span className={styles.score}>{t('sg_right', { n: String(r.right) })}</span>
                  </li>
                ))}
              </ol>
            )}
          </section>
        </>
      )}
    </main>
  );
}
