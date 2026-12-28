'use client';

import { useId, useState } from 'react';
import { CashIcon, CheckIcon, ChevronRightIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { helpService } from '@/lib/help/help-service';
import { findArticles, KINDS, type Article, type Kind } from '@/lib/help/help-rules';
import KindTile from './KindTile';
import WriteBox from './WriteBox';
import styles from './Help.module.css';

/**
 * A new message: what it is about, then one box. While they write, the answers that fit are shown, so many need not wait for a person.
 * Somebody signed in goes on to the talk itself; a visitor may leave an email for the answer.
 */
export default function HelpWrite({ usersId, place, about = null, text = '', articles, onArticle, onSent }: {
  usersId: string | null; place: string; about?: string | null; text?: string; articles: Article[]; onArticle: (a: Article) => void;
  onSent?: (m: { id: string; no: number; kind: Kind; body: string; picture: string | null }) => void;
}) {
  const { t, lang } = useLanguage();
  const [kind, setKind] = useState<Kind>(about ? 'money' : text ? 'question' : 'broken'), [email, setEmail] = useState(''), [words, setWords] = useState(text), [sent, setSent] = useState<number | null>(null);
  const name = useId(), fits = words.trim().length > 7 ? findArticles(articles, words).slice(0, 3) : [];
  const send = async (body: string, picture: string | null) => {
    const r = await helpService.write({ kind, body, place, about, email: usersId ? undefined : email, lang, picture });
    if (r.status !== 'Tell.sent' || !r.id) return r.status;
    if (onSent) onSent({ id: r.id, no: r.no ?? 0, kind, body, picture }); else setSent(r.no ?? 0);
    return null;
  };
  if (sent !== null) return (
    <div className={styles.page}><div className={styles.sent} role="status">
      <i aria-hidden="true"><CheckIcon size={30} /></i><b>{t('hc_sent')}</b><p>{t(usersId ? 'hc_sent_you' : email.trim() ? 'hc_sent_email' : 'hc_sent_none', { no: `#${sent}` })}</p>
      <button type="button" className={styles.link} onClick={() => { setSent(null); setWords(''); }}>{t('hc_another')}</button>
    </div></div>
  );
  return (
    <div className={styles.page}><div className={styles.write}>
      {about ? <p className={styles.about}><CashIcon size={22} />{t('hc_about')}</p> : <fieldset className={styles.kinds}>
        <legend>{t('hc_lead')}</legend>
        {KINDS.map((k) => <label key={k} className={styles.kind}><input type="radio" name={name} value={k} checked={kind === k} onChange={() => setKind(k)} /><KindTile kind={k} />{t(`hc_${k}`)}</label>)}
      </fieldset>}
      {!usersId && <input className={styles.email} type="email" autoComplete="email" inputMode="email" aria-label={t('hc_email')} placeholder={t('hc_email')} value={email} maxLength={200} onChange={(e) => setEmail(e.target.value)} />}
      <WriteBox label={t(`hc_${kind}`)} hint={t(about ? 'hc_hint_about' : `hc_hint_${kind}`)} min={5} usersId={usersId} value={text} onText={setWords} onSend={send} />
      {fits.length > 0 && <section className={styles.card} aria-live="polite"><h3 className={styles.cardTitle}>{t('hc_maybe')}</h3><ul className={styles.rows}>{fits.map((a) => <li key={a.slug}><button type="button" className={styles.row} onClick={() => onArticle(a)}><span>{a.title}</span><ChevronRightIcon size={20} /></button></li>)}</ul></section>}
    </div></div>
  );
}
