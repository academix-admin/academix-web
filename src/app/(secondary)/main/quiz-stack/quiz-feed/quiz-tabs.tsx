'use client';

import { useLanguage } from '@/context/LanguageContext';
import type { QuizTab } from '@/lib/stacks/feed-stack';
import styles from './quiz-feed.module.css';

const TABS: [QuizTab, string][] = [['you', 'fd_tab_you'], ['following', 'fd_tab_following'], ['games', 'fd_tab_games']];

/** What the Quiz tab shows. `over`: white, on top of the feed's picture. */
export default function QuizTabs({ value, onChange, over = false }: { value: QuizTab; onChange: (tab: QuizTab) => void; over?: boolean }) {
  const { t } = useLanguage();
  return (
    <div className={`${styles.tabs} ${over ? styles.over : styles.plain}`} role="group" aria-label={t('page_title_quiz')}>
      {TABS.map(([key, words]) => (
        <button key={key} type="button" aria-pressed={value === key} onClick={() => { if (value !== key) onChange(key); }}>{t(words)}</button>
      ))}
    </div>
  );
}
