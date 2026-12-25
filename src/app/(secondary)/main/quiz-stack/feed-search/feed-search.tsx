'use client';

import { useEffect, useState } from 'react';
import { Scaffold, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { Avatar } from '@academix-admin/avatar';
import { useToast } from '@academix-admin/toast';
import Seal from '@/components/Seal/Seal';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import ErrorView from '@/components/ErrorView/ErrorView';
import PageLoading from '@/components/Skeleton/PageLoading';
import FeedQuizRow from '@/components/FeedQuizRow/FeedQuizRow';
import FeedScene from '@/components/FeedScene/FeedScene';
import actions from '@/styles/actions.module.css';
import { feedService, type FeedPerson } from '@/lib/feed/feed-service';
import { useFeedSearch, useFeedTopics } from '@/lib/stacks/feed-stack';
import styles from './feed-search.module.css';

/** Find a quiz, a person or a question (Part XI). Nothing typed: the subjects, and what is rising near you. */
export default function FeedSearch() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  useNavTitle(t('fd_search'));
  const { userData } = useUserData();
  const { topics } = useFeedTopics(userData?.usersId, lang);
  const [text, setText] = useState('');
  const [asked, setAsked] = useState('');
  useEffect(() => { const w = window.setTimeout(() => setAsked(text.trim()), 300); return () => window.clearTimeout(w); }, [text]);
  const { found, reload, setFollowing } = useFeedSearch(lang, asked);
  const d = found.data;

  const follow = async (p: FeedPerson) => {
    setFollowing(p.id, !p.following);
    const now = await feedService.follow(p.id);
    setFollowing(p.id, now ?? p.following);
    if (now === null) toast.show({ id: 'fd-mark', tone: 'error', message: t('fd_not_saved') });
  };

  return (
    <Scaffold appBar={<Header title={t('fd_search')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <TextInput id="feed-search" name="feed-search" label={t('fd_search_label')} value={text} onChange={setText} maxLength={60}
          inputProps={{ enterKeyHint: 'search', autoComplete: 'off', type: 'search' }} classNames={authFieldClasses('default')} />
        {!asked && topics.topics.length > 0 && (
          <div className={styles.topics}>
            {topics.topics.map((x) => (
              <button key={x.key} type="button" onClick={() => { setText(x.name); setAsked(x.name); }}><i><FeedScene scene={x.key} still /></i>{x.name}</button>
            ))}
          </div>
        )}
        <div className={styles.found} aria-live="polite" aria-busy={found.state === 'loading'}>
          {found.state === 'loading' ? <PageLoading onRetry={reload} />
            : !d ? <ErrorView text={t('cf_load_failed')} buttonText={t('try_again')} onButtonClick={reload} />
            : !d.quizzes.length && !d.people.length ? (
              <section className={styles.none}>
                <h2>{t(asked ? 'fd_no_match' : 'fd_none_yet')}</h2>
                <p>{t('fd_none_yet_body')}</p>
                <button type="button" className={actions.primary} onClick={() => nav.push('feed_make')}>{t('fd_make')}</button>
              </section>
            ) : (
              <>
                {d.people.length > 0 && (
                  <section>
                    <h2>{t('fd_people')}</h2>
                    {d.people.map((p) => (
                      <div key={p.id} className={styles.person}>
                        <button type="button" className={styles.who} onClick={() => nav.push('host_page', { hostId: p.id })}>
                          <Avatar src={p.image} name={p.name} size={48} alt="" />
                          <span><b>{p.username} <Seal kind={p.seal} /></b><small>{t(p.quizzes === 1 ? 'fd_quiz' : 'fd_n_quizzes', { n: String(p.quizzes) })}</small></span>
                        </button>
                        <button type="button" className={styles.follow} aria-pressed={p.following} onClick={() => void follow(p)}>{t(p.following ? 'qd_following' : 'hp_follow')}</button>
                      </div>
                    ))}
                  </section>
                )}
                {d.quizzes.length > 0 && (
                  <section>
                    <h2>{t(!d.rising ? 'fd_quizzes' : d.state ? 'fd_rising_near' : 'fd_rising')}</h2>
                    <div className={styles.rows}>{d.quizzes.map((q) => <FeedQuizRow key={q.id} quiz={q} onOpen={() => nav.push('feed_play', { quizId: q.id })} />)}</div>
                  </section>
                )}
              </>
            )}
        </div>
      </div>
    </Scaffold>
  );
}
