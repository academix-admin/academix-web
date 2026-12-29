'use client';

import { useUserData } from '@/lib/stacks/user-stack';
import { useCallback, useEffect, useRef, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useAuthContext } from '@/providers/AuthProvider';
import { publicList } from '@/lib/public-lists';
import TopicPicture from '@/components/TopicPicture/TopicPicture';
import { CheckIcon, ForwardIcon } from '@/components/Icons/Icons';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { shareLink } from './share';
import styles from './practise.module.css';

/**
 * Free practice for anyone (ACADEMIX_PLAN 5.4g items 6 and 8): topics with 3+ practice-bank questions
 * (`practice_public_topics`), each one tap into a round, each with a link to send a friend. No account,
 * nothing stored. Empty until the practice bank has questions, and it says so. The list comes in pages; once it is more than a screenful
 * a topic can be found by name, among those already here at once and then by the server.
 */

type Topic = { topics_id: string; topics_identity: string; topics_image: string | null; questions: number };
type Loaded = { topics: Topic[] | null; more: boolean; error: boolean };
type Found = Loaded & { words: string };
const KEY = 'practise-public-topics', FIND_FROM = 8;
const none: Loaded = { topics: null, more: false, error: false };
const add = (list: Topic[], next: Topic[]) => [...list, ...next.filter((n) => !list.some((x) => x.topics_id === n.topics_id))];

export default function PractiseTopics() {
  const { theme } = useTheme();
  const { userData } = useUserData();
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { hasValidSession } = useAuthContext();
  const [state, demand, setState] = useDemandState<Loaded>(none, { key: `${KEY}:${lang}`, scope: 'public_flow', deps: [KEY, lang] });
  const [found, , setFound] = useDemandState<Found>({ ...none, words: '' }, { key: `${KEY}:find:${lang}`, scope: 'public_flow', deps: [lang] });
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState<string | null>(null);

  const read = useCallback(async (skip: number, find?: string): Promise<Loaded | null> => {
    const { data, error } = await publicList<{ status: string; topics: Topic[] | null; more: boolean }>('practice-topics', { l: lang, skip, find: find?.slice(0, 60) });
    return error || data?.status !== 'Practice.topics' ? null : { topics: data.topics ?? [], more: !!data.more, error: false };
  }, [lang]);

  useEffect(() => {
    demand(async ({ set }) => {
      const got = await read(0);
      set(got ?? { ...none, error: true });
    });
  }, [read, demand]);

  // A name: what is already here at once, then the server's answer. Only the last words typed are answered.
  const words = text.trim(), last = useRef('');
  last.current = words;
  useEffect(() => {
    if (!words) return;
    const wait = window.setTimeout(async () => {
      const got = await read(0, words);
      if (last.current === words) setFound({ ...(got ?? { ...none, error: true }), words });
    }, 350);
    return () => window.clearTimeout(wait);
  }, [words, read, setFound]);
  const here = (state.topics ?? []).filter((x) => x.topics_identity.toLowerCase().includes(words.toLowerCase()));
  const answered = !!words && found.words === words;
  const shown: Loaded = !words ? state : answered && !found.error ? found : { topics: here, more: false, error: false };
  const asking = !!words && !answered;

  const more = async () => {
    if (busy || !shown.topics) return;
    setBusy(true);
    const at = words, got = await read(shown.topics.length, at || undefined);
    setBusy(false);
    if (!got || last.current !== at) return;
    const next = { topics: add(shown.topics, got.topics ?? []), more: got.more, error: false };
    if (at) setFound({ ...next, words: at }); else setState(next);
  };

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
        {state.topics && (state.more || state.topics.length >= FIND_FROM) && (
          <input className={styles.find} type="search" value={text} onChange={(e) => setText(e.target.value)} placeholder={t('pp_find')} aria-label={t('pp_find')} autoComplete="off" enterKeyHint="search" />
        )}
        {!!words && !shown.topics?.length && (
          <p className={styles.state} role="status">{t(asking ? 'loading' : found.error ? 'pp_load_failed' : 'pp_no_match')}</p>
        )}
        {shown.topics && shown.topics.length > 0 && (
          <ul className={styles.list}>
            {shown.topics.map((topic) => (
              <li key={topic.topics_id} className={styles.row}>
                <Link className={styles.rowMain} href={`/practise/${topic.topics_id}`}>
                  <TopicPicture topic={topic.topics_identity} image={topic.topics_image} size={48} />
                  <span className={styles.rowWords}>
                    <span className={styles.rowTitle}>{topic.topics_identity}</span>
                    <span className={styles.rowSub}>{t(topic.questions === 1 ? 'pp_questions_one' : 'pp_questions', { n: String(topic.questions) })}</span>
                  </span>
                </Link>
                <button type="button" className={styles.send} data-done={copied === topic.topics_id || undefined} onClick={() => void share(topic)} aria-label={copied === topic.topics_id ? t('pp_copied') : t('pp_share_topic', { topic: topic.topics_identity })}>
                  {copied === topic.topics_id ? <CheckIcon size={22} /> : <ForwardIcon size={22} />}
                </button>
              </li>
            ))}
          </ul>
        )}
        {shown.more && <button type="button" className={styles.share} onClick={() => void more()} disabled={busy}>{t(busy ? 'loading' : 'pp_more')}</button>}
      </div>
    </main>
  );
}
