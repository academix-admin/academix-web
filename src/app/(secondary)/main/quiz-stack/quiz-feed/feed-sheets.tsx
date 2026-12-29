'use client';

import { useLanguage } from '@/context/LanguageContext';
import { useShareComments } from '@/lib/stacks/share-stack';
import ShareComments from '@/app/(public)/play/[code]/ShareComments';
import { CheckCircleIcon, ShieldIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import type { FeedCard } from '@/lib/feed/feed-rules';
import styles from './quiz-feed.module.css';

/** Why this one, in plain words, and how to see less of it. */
export function WhySheet({ card, onLess, onReport, onLikes }: { card: FeedCard; onLess: () => void; onReport: () => void; onLikes: () => void }) {
  const { t } = useLanguage();
  const words: Record<string, string> = {
    topic: t('fd_why_topic', { topic: card.topic_name }), follow: t('fd_why_follow', { name: card.maker.username }), state: t('fd_why_state'), finish: t('fd_why_finish'), new: t('fd_why_new'),
  };
  const why = card.why.map((k) => words[k]).filter(Boolean);
  return (
    <div className={styles.sheet}>
      <h2>{t('fd_why_title')}</h2>
      <ul className={styles.reasons}>{(why.length ? why : [t('fd_why_try')]).map((w) => <li key={w}><CheckCircleIcon size={20} />{w}</li>)}</ul>
      <button type="button" className={actions.primary} onClick={onLikes}>{t('fd_change_likes')}</button>
      {!card.maker.me && <button type="button" className={actions.secondary} onClick={onLess}>{t('fd_less')}</button>}
      {!card.maker.me && <button type="button" className={actions.link} onClick={onReport}>{t('fd_report')}</button>}
    </div>
  );
}

export function ReportSheet({ onSend }: { onSend: (words: string) => void }) {
  const { t } = useLanguage();
  return (
    <div className={styles.sheet}>
      <h2>{t('fd_report_title')}</h2>
      {['wrong', 'rude', 'copied', 'other'].map((k) => <button key={k} type="button" className={actions.secondary} onClick={() => onSend(k)}>{t(`fd_report_${k}`)}</button>)}
    </div>
  );
}

/** The shield is about the answers, never about the person. */
export function CheckedSheet({ card }: { card: FeedCard }) {
  const { t } = useLanguage();
  return (
    <div className={styles.sheet}>
      <span className={styles.bigShield}><ShieldIcon size={52} /></span>
      <h2>{t('fd_checked')}</h2>
      <p>{t('fd_checked_body')}</p>
      <p className={styles.soft}>{card.title}</p>
    </div>
  );
}

export function CommentsSheet({ card }: { card: FeedCard }) {
  const { comments, reload, loadMore } = useShareComments(card.code);
  return <div className={styles.sheet}><ShareComments code={card.code} comments={comments} onChanged={reload} onMore={() => void loadMore()} /></div>;
}
