'use client';

import { useUserData } from '@/lib/stacks/user-stack';
import { useEffect, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useDemandState } from '@academix-admin/state-stack';
import { Avatar } from '@academix-admin/avatar';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useAuthContext } from '@/providers/AuthProvider';
import { supabaseBrowser } from '@/lib/supabase/client';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { shareLink } from './share';
import styles from './practise.module.css';

/**
 * Free practice for anyone (ACADEMIX_PLAN 5.4g items 6 and 8): topics with 3+ practice-bank questions
 * (`practice_public_topics`), each one tap into a round, each with a link to send a friend. No account,
 * nothing stored. Empty until the practice bank has questions, and it says so.
 */

type Topic = { topics_id: string; topics_identity: string; topics_image: string | null; questions: number };
type Loaded = { topics: Topic[] | null; error: boolean };
const KEY = 'practise-public-topics';

export default function PractiseTopics() {
  const { theme } = useTheme();
  const { userData } = useUserData();
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { hasValidSession } = useAuthContext();
  const [state, demand] = useDemandState<Loaded>({ topics: null, error: false }, { key: KEY, scope: 'public_flow', deps: [KEY, lang] });
  const [copied, setCopied] = useState<string | null>(null);

  useEffect(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('practice_public_topics', { p_locale: lang });
      if (error || data?.status !== 'Practice.topics') { set({ topics: null, error: true }); return; }
      set({ topics: (data.topics ?? []) as Topic[], error: false });
    });
  }, [lang, demand]);

  const share = async (topic: Topic) => {
    const done = await shareLink(`/practise/${topic.topics_id}`, t('pp_share_text', { topic: topic.topics_identity }), userData?.usersUsername);
    if (done === 'copied') { setCopied(topic.topics_id); window.setTimeout(() => setCopied(null), 2500); }
  };

  return (
    <main className={styles.page} data-theme-mode={theme}>
      <PinnedHeader
        title={t('pp_title')}
        theme={theme as 'light' | 'dark'}
        showBack
        onBack={() => (window.history.length > 1 ? router.back() : router.replace(hasValidSession ? '/main' : '/'))}
        rightContent={!hasValidSession && (
          <Link className={styles.logoLink} href="/">
            <Image src="/assets/image/academix-logo.png" alt="Academix" width={36} height={36} priority />
          </Link>
        )}
      />
      <div className={styles.inner}>
        <header className={styles.top}>
          <h1 className={styles.title}>{t('pp_heading')}</h1>
          <p className={styles.lead}>{t('pp_lead')}</p>
        </header>

        {state.topics === null && !state.error && <div className={styles.skeleton} aria-hidden="true" />}
        {state.error && <p className={styles.state} role="status">{t('pp_load_failed')}</p>}
        {state.topics && state.topics.length === 0 && (
          <div className={styles.empty}>
            <p className={styles.emptyTitle}>{t('pp_empty_title')}</p>
            <p className={styles.state}>{t('pp_empty_body')}</p>
            {!hasValidSession && <Link className={styles.primary} href="/signup">{t('pp_sign_up')}</Link>}
          </div>
        )}
        {state.topics && state.topics.length > 0 && (
          <ul className={styles.list}>
            {state.topics.map((topic) => (
              <li key={topic.topics_id} className={styles.row}>
                <Link className={styles.rowMain} href={`/practise/${topic.topics_id}`}>
                  <Avatar src={topic.topics_image} name={topic.topics_identity} size={44} shape="rounded" alt="" />
                  <span className={styles.rowWords}>
                    <span className={styles.rowTitle}>{topic.topics_identity}</span>
                    <span className={styles.rowSub}>{t(topic.questions === 1 ? 'pp_questions_one' : 'pp_questions', { n: String(topic.questions) })}</span>
                  </span>
                </Link>
                <button type="button" className={styles.share} onClick={() => void share(topic)} aria-label={t('pp_share_topic', { topic: topic.topics_identity })}>
                  {copied === topic.topics_id ? t('pp_copied') : t('pp_share')}
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>
    </main>
  );
}
