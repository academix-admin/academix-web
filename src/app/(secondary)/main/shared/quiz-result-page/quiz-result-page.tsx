'use client';

import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { QuizResultBody } from './quiz-result-body';
import styles from './quiz-result-page.module.css';

/**
 * A finished quiz (ACADEMIX_PLAN 5.4b, 22 Dec; opened from Home's history and a transaction): the
 * shared result body in a page with a static header. The end of a quiz shows the same body.
 */
export default function QuizResultPage({ poolsId }: { poolsId: string }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_quiz_result'));
  return (
    <Scaffold bodyClassName={styles.body} appBar={<Header title={t('qr_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <QuizResultBody poolsId={poolsId} />
    </Scaffold>
  );
}
