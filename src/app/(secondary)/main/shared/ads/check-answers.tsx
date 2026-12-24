'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './ads.module.css';

/**
 * Check answers (_label_01; owner 24 Dec 2026: data labelling for play credit). One question at a time with one answer
 * marked: Right, Wrong or Not sure. Some items are planted checks; catching them keeps the pay flowing. The standing
 * shows today's count, quality (after the first checks), what is pending and when it pays.
 */

type Item = { ticket_id: string; question: string; options: { text: string; marked: boolean }[] };
type Standing = { today: number; cap: number; answered: number; checks_seen: number; quality: number | null; min_checks: number; min_quality: number;
  pending: number; paid_total: number; reward: number; payout_at: number };

export default function CheckAnswers() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('lbl_title'));
  const [item, setItem] = useState<Item | null>(null);
  const [standing, setStanding] = useState<Standing | null>(null);
  const [status, setStatus] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<{ text: string; good: boolean } | null>(null);

  const next = useCallback(async () => {
    setBusy(true);
    const { data, error } = await supabaseBrowser.rpc('label_next', { p_locale: lang });
    setBusy(false);
    if (error || !data) { setStatus('Label.error'); setItem(null); return; }
    if (data.standing) setStanding(data.standing as Standing);
    if (data.status !== 'Label.ok') { setStatus(data.status); setItem(null); return; }
    setStatus(null); setItem(data as Item);
  }, [lang]);
  useEffect(() => { void next(); }, [next]);

  const answer = async (a: 'right' | 'wrong' | 'unsure') => {
    if (!item || busy) return;
    setBusy(true); setNote(null);
    const { data } = await supabaseBrowser.rpc('label_answer', { p_ticket: item.ticket_id, p_answer: a });
    setBusy(false);
    if (data?.standing) setStanding(data.standing as Standing);
    const s = String(data?.status ?? '');
    if (s === 'Label.paid') setNote({ text: t('lbl_paid', { amount: String(Math.round(data.paid)) }), good: true });
    else if (s === 'Label.quality_low') setNote({ text: t('lbl_quality_low'), good: false });
    else if (s === 'Label.pot_empty') setNote({ text: t('lbl_pot_empty'), good: false });
    void next();
  };

  const q = standing?.quality;
  return (
    <Scaffold appBar={<Header title={t('lbl_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page} style={{ maxWidth: 720 }}>
        <p className={styles.sub}>{t('lbl_lead')}</p>
        {standing && (
          <div className={styles.stats}>
            <div className={styles.stat}><b>{standing.today}/{standing.cap}</b><span>{t('lbl_today')}</span></div>
            <div className={styles.stat}><b>{q == null ? '–' : `${Math.round(q * 100)}%`}</b><span>{t('lbl_quality')}</span></div>
            <div className={styles.stat}><b>{Math.round(standing.pending)}</b><span>{t('lbl_pending', { at: String(standing.payout_at) })}</span></div>
            <div className={styles.stat}><b>{Math.round(standing.paid_total)}</b><span>{t('lbl_paid_total')}</span></div>
          </div>
        )}
        {standing && standing.checks_seen < standing.min_checks && <p className={styles.sub}>{t('lbl_warmup', { n: String(standing.min_checks - standing.checks_seen) })}</p>}
        {note && <p className={note.good ? styles.good : styles.problem} role="status">{note.text}</p>}
        {status && <p className={styles.problem} role="status">{t(`lbl_s_${status.replace('Label.', '')}`)}</p>}
        {!item && !status && <div className={styles.skeleton} aria-hidden="true" />}
        {item && (
          <section className={styles.preview} aria-labelledby="lbl-q">
            <h2 id="lbl-q" className={styles.previewTitle}>{item.question}</h2>
            <ul className={styles.list} style={{ background: 'transparent' }}>
              {item.options.map((o, i) => (
                <li key={i} className={styles.row} style={{ cursor: 'default', background: o.marked ? 'var(--accent-soft)' : undefined }}>
                  <span className={styles.rowWords}><span className={styles.rowTitle}>{o.text}</span></span>
                  {o.marked && <span className={`${styles.pill} ${styles.pillLive}`}>{t('lbl_marked')}</span>}
                </li>
              ))}
            </ul>
            <p className={styles.sub}>{t('lbl_ask')}</p>
            <div className={styles.headRow} style={{ justifyContent: 'flex-start', flexWrap: 'wrap' }}>
              <button type="button" className={styles.inline} disabled={busy} onClick={() => void answer('right')}>{t('lbl_right')}</button>
              <button type="button" className={styles.inline} disabled={busy} onClick={() => void answer('wrong')}>{t('lbl_wrong')}</button>
              <button type="button" className={styles.quietBtn} disabled={busy} onClick={() => void answer('unsure')}>{t('lbl_unsure')}</button>
            </div>
          </section>
        )}
      </div>
    </Scaffold>
  );
}
