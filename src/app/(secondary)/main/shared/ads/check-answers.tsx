'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { Header } from '@academix-admin/header';
import { CheckCircleIcon, CheckIcon, CloseIcon, HelpIcon } from '@/components/Icons/Icons';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import actions from '@/styles/actions.module.css';
import styles from './check-answers.module.css';

/**
 * Check answers (_label_01; owner 24 Dec 2026: data labelling for play credit). One question at a time with one answer
 * marked: Right, Wrong or Not sure. Some items are planted checks; catching them keeps the pay flowing. The standing
 * shows today's count, quality (after the first checks), what is pending and when it pays.
 */

type Item = { ticket_id: string; question: string; options: { text: string; marked: boolean }[] };
type Standing = { today: number; cap: number; answered: number; checks_seen: number; quality: number | null; min_checks: number; min_quality: number;
  pending: number; paid_total: number; reward: number; payout_at: number };
type Desk = { item: Item | null; standing: Standing | null; status: string | null };
type Say = 'right' | 'wrong' | 'unsure';
const NONE: Desk = { item: null, standing: null, status: null };
const REPLIES: [Say, typeof CheckIcon][] = [['wrong', CloseIcon], ['unsure', HelpIcon], ['right', CheckIcon]];

export default function CheckAnswers() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('lbl_title'));
  // The question in hand stays in hand: leaving and coming back shows it again, not a new one.
  const [desk, , setDesk] = useDemandState<Desk>(NONE, { key: `label:${userData?.usersId ?? ''}:${lang}`, scope: 'secondary_flow', persist: false, deps: [userData?.usersId, lang] });
  const { item, standing, status } = desk ?? NONE;
  const held = useRef(desk ?? NONE); held.current = desk ?? NONE;
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<{ text: string; good: boolean } | null>(null);

  const next = useCallback(async () => {
    setBusy(true);
    const { data, error } = await supabaseBrowser.rpc('label_next', { p_locale: lang });
    setBusy(false);
    const at = (data?.standing as Standing | undefined) ?? held.current.standing;
    setDesk(error || !data ? { item: null, standing: at, status: 'error' }
      : data.status !== 'Label.ok' ? { item: null, standing: at, status: String(data.status).replace('Label.', '') } : { item: data as Item, standing: at, status: null });
  }, [lang, setDesk]);
  useEffect(() => { if (!held.current.item) void next(); }, [next]);
  usePageLifecycle(nav, { onResume: () => { if (held.current.status === 'phone_needed') void next(); } }, [next]);     // back from confirming it

  const answer = async (a: Say) => {
    if (!item || busy) return;
    setBusy(true); setNote(null);
    const { data, error } = await supabaseBrowser.rpc('label_answer', { p_ticket: item.ticket_id, p_answer: a });
    if (error) { setBusy(false); setNote({ text: t('lbl_not_sent'), good: false }); return; }
    if (data?.standing) { held.current = { ...held.current, standing: data.standing as Standing }; }
    const s = String(data?.status ?? '');
    if (s === 'Label.paid') setNote({ text: t('lbl_paid', { amount: String(Math.round(data.paid)) }), good: true });
    else if (s === 'Label.quality_low') setNote({ text: t('lbl_quality_low'), good: false });
    else if (s === 'Label.pot_empty') setNote({ text: t('lbl_pot_empty'), good: false });
    void next();
  };

  const q = standing?.quality, warm = standing && standing.checks_seen < standing.min_checks ? standing.min_checks - standing.checks_seen : 0;
  return (
    <Scaffold appBar={<Header title={t('lbl_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {note && <p className={`${styles.said} ${note.good ? '' : styles.held}`} role="status">{note.text}</p>}
        {status ? (
          <div className={styles.empty} role="status">
            <h2>{t(`lbl_s_${status}`)}</h2>
            {status === 'phone_needed' && <button type="button" className={actions.primary} onClick={() => void nav.push('confirm_phone')}>{t('pcr_add_phone')}</button>}
            {status === 'error' && <button type="button" className={actions.primary} disabled={busy} onClick={() => void next()}>{t('try_again')}</button>}
          </div>
        ) : !item ? <div className={styles.wait} role="status" aria-label={t('loading')} /> : (
          <>
            <h2 className={styles.question}>{item.question}</h2>
            <ul className={styles.options}>
              {item.options.map((o, i) => (
                <li key={i} className={`${styles.option} ${o.marked ? styles.marked : ''}`}>
                  <span>{o.text}</span>
                  {o.marked && <span className={styles.tag}><CheckCircleIcon size={20} />{t('lbl_marked')}</span>}
                </li>
              ))}
            </ul>
            <div className={styles.ask} role="group" aria-labelledby="lbl-ask">
              <p id="lbl-ask">{t('lbl_ask')}</p>
              <div className={styles.replies}>
                {REPLIES.map(([say, Icon]) => <button key={say} type="button" data-say={say} className={styles.reply} disabled={busy} onClick={() => void answer(say)}><Icon size={22} />{t(`lbl_${say}`)}</button>)}
              </div>
            </div>
          </>
        )}
        {standing && (
          <dl className={styles.standing}>
            <div><dt>{t('lbl_today')}</dt><dd>{standing.today}/{standing.cap}</dd></div>
            <div><dt>{t('lbl_quality')}</dt><dd>{q == null ? '–' : `${Math.round(q * 100)}%`}</dd></div>
            <div><dt>{t('lbl_pending', { at: String(standing.payout_at) })}</dt><dd>{Math.round(standing.pending)}</dd></div>
            <div><dt>{t('lbl_paid_total')}</dt><dd>{Math.round(standing.paid_total)}</dd></div>
          </dl>
        )}
        <p className={styles.note}>{warm ? t('lbl_warmup', { n: String(warm) }) : t('lbl_lead')}</p>
      </div>
    </Scaffold>
  );
}
