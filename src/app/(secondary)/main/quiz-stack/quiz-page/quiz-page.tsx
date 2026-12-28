'use client';

import { useEffect, useState } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useSearchController } from '@academix-admin/search-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useJoinCodeIntent, usePlayAgainIntent } from '@/lib/stacks/quiz-intent-stack';
import { useFeedTopics, useQuizTab } from '@/lib/stacks/feed-stack';
import QuizFeed from '../quiz-feed/quiz-feed';
import FeedPick from '../quiz-feed/feed-pick';
import QuizBar from './quiz-bar';
import QuizGames from './quiz-games';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * The Quiz tab: the feed (For you, Following) or the games, under one bar that stays put (ACADEMIX_PLAN Part XI). The feed asks what you like once,
 * first. While the server has no feed (its migration not applied), or it can't be reached, this is the games page, as before.
 */
export default function QuizPage() {
  const nav = useNav();
  const { t, lang } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_quiz'));
  const { userData } = useUserData();
  const { topics, reload, pick } = useFeedTopics(userData?.usersId, lang);
  const [tab, setTab] = useQuizTab();
  const [picking, setPicking] = useState(false);
  const unpick = useStepBack(picking ? 'pick' : null, () => setPicking(false));   // it covers the tab, so Back closes it
  const search = useSearchController();   // the games' search, opened from the bar

  // 5.4d: Play again at the end of a quiz leaves the topic here; open Choose how to play for it on the
  // Quiz tab (it arrives ready with the last way and entry), once.
  const [playAgain, setPlayAgain] = usePlayAgainIntent();
  useEffect(() => {
    if (!playAgain) return;
    const topicsId = playAgain;
    setPlayAgain(null);
    void (async () => {
      const quiz = await nav.goToGroupId('quiz-stack');
      quiz.push('quiz_challenge', { topicsId, pType: 'public' });
    })();
  }, [playAgain]);
  // "Join with a code" (Home) is answered by the games page's title.
  const [joinCode] = useJoinCodeIntent();
  useEffect(() => { if (joinCode) setTab('games'); }, [joinCode, setTab]);
  usePageLifecycle(nav, { onResume: () => { if (topics.state === 'failed') reload(); } }, [topics.state, reload]);

  if (topics.state === 'loading') return <PageLoading card onRetry={reload} />;
  const feed = topics.state === 'ready' && topics.topics.length > 0;
  if (feed && tab !== 'games' && (picking || !topics.chosen)) {
    return (
      <FeedPick
        topics={topics.topics} first={!topics.chosen} onCancel={unpick} onGames={() => setTab('games')}
        onSave={async (keys) => { const ok = await pick(keys); if (ok) setPicking(false); return ok; }}
      />
    );
  }
  const games = !feed || tab === 'games';
  // Side by side, not nested: the games' scroller has to be the page's own child for the tab bar to hide as it scrolls.
  return (
    <>
      <QuizBar value={feed ? tab : null} onChange={setTab} onMake={() => nav.push('feed_make')} onSearch={games ? search[1].open : () => nav.push('feed_search')} />
      {games ? <QuizGames search={search} onFree={feed ? () => setTab('you') : undefined} /> : <QuizFeed key={tab} mode={tab} onTab={setTab} onPick={() => setPicking(true)} />}
    </>
  );
}
