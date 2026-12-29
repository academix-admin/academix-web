'use client';

import { useState } from 'react';
import { Avatar } from '@academix-admin/avatar';
import { CheckCircleIcon, ChevronRightIcon, CommentIcon, EditNoteIcon, FindIcon, WarningIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { findArticles, TOPICS, waitWords, type Article, type HelpMe, type HelpPublic, type TalkRow } from '@/lib/help/help-rules';
import { momentWords } from '@/utils/moment-words';
import TalkRows from './TalkRows';
import styles from './Help.module.css';

const FIRST = 5;
/**
 * The help centre's first page (owner, 28 Dec 2026: "like how fintechs have theirs"): who is here to help, my messages, whether something
 * is slow, and the answers to search. The same on the public Help page and inside the app.
 */
export default function HelpHome({ data, failed, name, me, all, onAll, onRetry, onArticle, onWrite, onMessages, onTalk }: {
  data: HelpPublic | null; failed: boolean; name?: string | null; me?: HelpMe | null; /** Every answer is open: the page keeps it, so Back closes it. */ all: boolean; onAll: () => void; onRetry: () => void;
  onArticle: (a: Article) => void; onWrite: (text?: string) => void; onMessages?: () => void; onTalk?: (r: TalkRow) => void;
}) {
  const { t, lang } = useLanguage();
  const [find, setFind] = useState('');
  const articles = data?.articles ?? [], team = data?.team ?? [], found = find.trim() ? findArticles(articles, find) : null, wait = waitWords(data?.minutes);
  const row = (a: Article) => <li key={a.slug}><button type="button" className={styles.row} onClick={() => onArticle(a)}><span>{a.title}</span><ChevronRightIcon size={20} /></button></li>;
  return (
    <div className={styles.home}><div className={styles.homeGrid}>
      <div className={styles.column}>
        {team.length > 0 && <ul className={styles.faces} aria-label={t('hc_team')}>{team.map((a, i) => <li key={`${a.name}${i}`} className={a.on ? styles.on : undefined}><Avatar src={a.image} name={a.name} size={48} /></li>)}</ul>}
        <header><h2 className={styles.hello}>{name && <span>{t('hc_hi', { name })}</span>}{t('hc_how')}</h2>{wait && <p className={styles.wait}>{t(wait[0], { n: wait[1] })}</p>}</header>
        {data?.status.map((s) => (
          <p key={s.id} className={styles.trouble} data-over={!!s.ended} role="status">{s.ended ? <CheckCircleIcon size={22} /> : <WarningIcon size={22} />}<span>{s.ended ? `${t('hc_fixed')} ${s.words}` : s.words}<small>{momentWords(s.ended ?? s.at, lang)}</small></span></p>
        ))}
        <ul className={styles.card}>
          {onMessages && <li><button type="button" className={styles.row} onClick={onMessages}><span className={styles.tile}><CommentIcon size={22} /></span><span>{t('hc_messages')}</span>{!!me?.new && <span className={styles.badge} aria-label={t('hc_new_n', { n: me.new })}>{me.new}</span>}<ChevronRightIcon size={20} /></button></li>}
          <li><button type="button" className={styles.row} onClick={() => onWrite()}><span className={styles.tile}><EditNoteIcon size={22} /></span><span>{t('hc_write')}</span><ChevronRightIcon size={20} /></button></li>
        </ul>
        {me?.last && onTalk && <section className={styles.card}><h3 className={styles.cardTitle}>{t('hc_last')}</h3><TalkRows rows={[me.last]} onOpen={onTalk} /></section>}
      </div>
      <div className={styles.column}>
        <section className={styles.card} aria-label={t('hc_answers')}>
          <label className={styles.find}><FindIcon size={22} /><input type="search" value={find} maxLength={80} placeholder={t('hc_find')} aria-label={t('hc_find')} onChange={(e) => setFind(e.target.value)} /></label>
          {!data ? (failed ? <div className={styles.none}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={onRetry}>{t('try_again')}</button></div> : <div className={styles.none} style={{ minHeight: 240 }} aria-busy="true" />)
            : found ? (found.length ? <ul className={styles.rows} aria-live="polite">{found.map(row)}</ul> : <div className={styles.none}><p>{t('hc_not_found')}</p><button type="button" className={styles.quiet} onClick={() => onWrite(find.trim())}>{t('hc_write')}</button></div>)
            : all ? TOPICS.map((x) => { const list = articles.filter((a) => a.topic === x); return list.length > 0 && <div key={x}><h3 className={styles.topic}>{t(`hc_topic_${x}`)}</h3><ul className={styles.rows}>{list.map(row)}</ul></div>; })
            : <ul className={styles.rows}>{articles.slice(0, FIRST).map(row)}{articles.length > FIRST && <li><button type="button" className={`${styles.row} ${styles.link}`} onClick={onAll}>{t('hc_all')}</button></li>}</ul>}
        </section>
      </div>
    </div></div>
  );
}
