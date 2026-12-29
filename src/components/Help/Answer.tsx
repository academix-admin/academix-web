'use client';

import { useState, type ReactNode } from 'react';
import { ChevronRightIcon, EditNoteIcon, ForwardIcon } from '@/components/Icons/Icons';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { shareLink } from '@/app/(public)/practise/share';
import { aboutPaidGames, blocksOf, type Article } from '@/lib/help/help-rules';
import styles from './Help.module.css';

/** One answer, a way to the page it is about, others near it, and a person when it was not enough. */
export default function Answer({ a, near, go, onArticle, onWrite }: { a: Article; near: Article[]; go?: ReactNode; onArticle: (a: Article) => void; onWrite: () => void }) {
  const { t } = useLanguage(), { userData } = useUserData();
  const [copied, setCopied] = useState(false);
  const share = async () => { if ((await shareLink(`/help/${a.slug}`, a.title, userData?.usersUsername)) === 'copied') { setCopied(true); window.setTimeout(() => setCopied(false), 2500); } };
  return (
    <div className={styles.page}>
      <article className={styles.article}>
        <h2>{a.title}</h2>
        {blocksOf(a.body).map((b, i) => (b.type === 'p' ? <p key={i}>{b.items[0]}</p> : b.type === 'ol' ? <ol key={i}>{b.items.map((x) => <li key={x}>{x}</li>)}</ol> : <ul key={i}>{b.items.map((x) => <li key={x}>{x}</li>)}</ul>))}
        <button type="button" className={styles.quiet} style={{ justifySelf: 'start' }} onClick={() => void share()}><ForwardIcon size={20} />{t(copied ? 'pp_copied' : 'pp_share')}</button>
      </article>
      {aboutPaidGames(a.slug) && <PaidSoon />}
      {go}
      <ul className={styles.card}><li><button type="button" className={styles.row} onClick={onWrite}><span className={styles.tile}><EditNoteIcon size={22} /></span><span>{t('hc_still')}</span><ChevronRightIcon size={20} /></button></li></ul>
      {near.length > 0 && <section className={styles.card}><h3 className={styles.cardTitle}>{t('hc_near')}</h3><ul className={styles.rows}>{near.map((x) => <li key={x.slug}><button type="button" className={styles.row} onClick={() => onArticle(x)}><span>{x.title}</span><ChevronRightIcon size={20} /></button></li>)}</ul></section>}
    </div>
  );
}
