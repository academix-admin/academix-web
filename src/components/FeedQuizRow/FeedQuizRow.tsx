'use client';

import { useLanguage } from '@/context/LanguageContext';
import FeedScene from '@/components/FeedScene/FeedScene';
import Seal from '@/components/Seal/Seal';
import { ChevronRightIcon, ShieldIcon } from '@/components/Icons/Icons';
import { short, type FeedQuiz } from '@/lib/feed/feed-rules';
import styles from './FeedQuizRow.module.css';

/** A quiz in a list: its picture, its name, who made it. Search, a maker's page, saved and the feed's side all use this one. */
export default function FeedQuizRow({ quiz: q, note, onOpen }: { quiz: FeedQuiz; note?: string; onOpen: () => void }) {
  const { t, lang } = useLanguage();
  const maker = q.maker.official ? 'Academix' : q.maker.username;
  const facts = [t(q.questions === 1 ? 'fd_question' : 'fd_questions', { n: String(q.questions) }), q.plays > 0 ? t(q.plays === 1 ? 'fd_plays_one' : 'fd_plays', { n: short(q.plays, lang) }) : null];
  return (
    <button type="button" className={styles.row} onClick={onOpen}>
      <span className={styles.pic}><FeedScene scene={q.scene} still /></span>
      <span className={styles.words}>
        <span className={styles.title}>{q.title}</span>
        <span className={styles.facts}>{note ?? <>{maker} {q.maker.seal && <Seal kind={q.maker.seal} size={16} />} · {facts.filter(Boolean).join(' · ')}</>}</span>
      </span>
      {q.checked && <span className={styles.shield}><ShieldIcon size={20} label={t('fd_checked')} /></span>}
      <ChevronRightIcon size={22} className={styles.go} />
    </button>
  );
}
