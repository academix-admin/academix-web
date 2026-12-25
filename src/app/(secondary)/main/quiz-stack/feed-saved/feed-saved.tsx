'use client';

import { Scaffold, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import FeedQuizRow from '@/components/FeedQuizRow/FeedQuizRow';
import actions from '@/styles/actions.module.css';
import { useFeedList } from '@/lib/stacks/feed-stack';
import styles from '../feed-search/feed-search.module.css';

/** Quizzes kept from the feed, newest first. Read fresh each time it opens. */
export default function FeedSaved() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  useNavTitle(t('fd_saved_title'));
  const { list, reload, more } = useFeedList(lang, 'saved');
  const rows = list.data?.quizzes ?? [];
  return (
    <Scaffold appBar={<Header title={t('fd_saved_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {list.state === 'loading' ? <PageLoading onRetry={reload} />
          : list.state === 'failed' ? <ErrorView text={t('cf_load_failed')} buttonText={t('try_again')} onButtonClick={reload} />
          : !rows.length ? (
            <section className={`${styles.found} ${styles.none}`}>
              <h2>{t('fd_saved_none')}</h2><p>{t('fd_saved_none_body')}</p>
              <button type="button" className={actions.primary} onClick={() => void nav.goToGroupId('quiz-stack').then((quiz) => quiz.popToRoot())}>{t('fd_start')}</button>
            </section>
          ) : (
            <>
              <div className={styles.rows}>{rows.map((q) => <FeedQuizRow key={q.id} quiz={q} onOpen={() => nav.push('feed_play', { quizId: q.id })} />)}</div>
              {list.data?.before && <button type="button" className={actions.secondary} onClick={() => void more()}>{t('share_comments_more')}</button>}
            </>
          )}
      </div>
    </Scaffold>
  );
}
