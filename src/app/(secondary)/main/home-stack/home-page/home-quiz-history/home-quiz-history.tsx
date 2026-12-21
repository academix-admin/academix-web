'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './home-quiz-history.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserData } from '@/models/user-data';
import { BackendQuizHistory } from '@/models/quiz-history';
import { QuizHistory } from '@/models/quiz-history';
import { PaginateModel } from '@/models/paginate-model';
import Image from 'next/image';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useViewState } from '@/hooks/use-view-state';
import { usePinnedState } from '@/hooks/pinned-state-hook';
import { useNav, useInfiniteScrollObserver } from '@academix-admin/navigation-stack';
import { SearchViewer, useSearchController } from '@academix-admin/search-viewer';
import type { SearchResult } from '@academix-admin/search-viewer';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';

// Format date to match the screenshot (e.g., "Jun 11 at 10:52AM")
function formatDate(dateString: string, lang: string): string {
  const date = new Date(dateString);
  const options: Intl.DateTimeFormatOptions = {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true
  };
  return date.toLocaleDateString(lang, options);
}


function getInitials(text: string): string {
  const words = text.trim().split(' ');
  if (words.length === 1) return words[0][0].toUpperCase();
  return (words[0][0] + words[1][0]).toUpperCase();
}

function formatAmount(amount: number): string {
  return amount.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",").replace('-', '');
}



// Format rank with translation support
function formatRank(rank: number, t: (key: string, params?: any) => string): string {
  if (rank === 1) return t('rank_1st', { rank });
  if (rank === 2) return t('rank_2nd', { rank });
  if (rank === 3) return t('rank_3rd', { rank });
  return t('rank_other', { rank });
}

// Single row — used by BOTH the normal list and the SearchViewer results, so they can never drift
// apart into two different-looking UIs for the same data.
/** Time spent answering, plainly: "850ms", "1.4s", "22s", "2m 5s". */
function formatSpent(seconds: number): string {
  if (seconds < 1) return `${Math.round(seconds * 1000)}ms`;
  if (seconds < 60) return `${Number(seconds.toFixed(1))}s`;
  return `${Math.floor(seconds / 60)}m ${Math.round(seconds % 60)}s`;
}

function QuizHistoryRow({ quiz, onClick, style }: { quiz: QuizHistory; onClick: () => void; style?: React.CSSProperties }) {
  const { t, lang } = useLanguage();
  const coins = quiz.poolsMembersPaidAmount;
  const spent = quiz.poolsCompletedQuestionTrackerTime > 0 ? t('hist_time', { time: formatSpent(quiz.poolsCompletedQuestionTrackerTime) }) : null;
  // One quiz in words (ACADEMIX_PLAN 5.4b, 21 Dec): the place, the points, how many questions were
  // answered and how long it took, with the coins it paid at the end. It was four icons beside bare
  // numbers ("275", "0ms", "0 / 3").
  const facts = [
    t('hist_place', { place: formatRank(quiz.poolsMembersRank, t) }),
    t('hist_points', { points: Math.round(quiz.poolsMembersPoints).toLocaleString(lang) }),
    t('hist_answered', { done: String(quiz.poolsCompletedQuestionTrackerSize), total: String(quiz.challengeQuestionCount) }),
    ...(spent ? [spent] : []),
  ];
  return (
    <button type="button" className={styles.row} onClick={onClick} style={style}>
      {quiz.topicsImage ? (
        <Image className={styles.rowImage} src={quiz.topicsImage} alt="" width={40} height={40} />
      ) : (
        <span className={styles.rowInitials} aria-hidden="true">{getInitials(quiz.topicsIdentity)}</span>
      )}
      <span className={styles.rowText}>
        <span className={styles.rowTopic}>{quiz.topicsIdentity}</span>
        <span className={styles.rowFacts}>{facts.join(' · ')}</span>
        <span className={styles.rowDate}>{formatDate(quiz.poolsMembersCreatedAt, lang)}</span>
      </span>
      <span className={coins > 0 ? styles.rowCoins : styles.rowCoinsNone}>
        {coins > 0 ? t('hist_coins_won', { coins: formatAmount(coins) }) : t('hist_no_coins')}
      </span>
    </button>
  );
}

export default function HomeQuizHistory({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const nav = useNav();
  const { userData, userData$ } = useUserData();
  const { ref: pinnedRef, stuck } = usePinnedState<HTMLHeadingElement>({ offset: 0 });
  const loaderRef = useInfiniteScrollObserver({ onLoadMore: () => callPaginate() });


  const [paginateModel, setPaginateModel] = useState<PaginateModel>(new PaginateModel());
  const [firstLoaded, setFirstLoaded] = useState(false);
  const [historyLoading, setHistoryLoading] = useState(false);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const [hasError, setHasError] = useState(false);


  const [quizHistoryData, demandQuizHistoryData, setQuizHistoryData, { isHydrated }] = useDemandState<QuizHistory[]>(
    [],
    {
      key: "quizHistoryData",
      persist: true,
//       ttl: 3600,
      scope: "secondary_flow",
      deps: [lang],
    }
  );


//   useEffect(() => {
//     console.log('stuck',stuck);
//   }, [stuck]);


  const fetchQuizHistory = useCallback(async (userData: UserData, limitBy: number, paginateModel: PaginateModel): Promise<QuizHistory[]> => {
    if (!userData) return [];

    try {

      const { data, error } = await supabaseBrowser.rpc("fetch_user_quiz_history", {
        p_locale: lang,
        p_limit_by: limitBy,
        p_after_histories: paginateModel.toJson(),
      });

      if (error) {
        console.error("[HomeQuizHistory] error:", error);
        setHasError(true);
        return [];
      }
      setHasError(false);
      return (data || []).map((row: BackendQuizHistory) => new QuizHistory(row));
    } catch (err) {
      console.error("[HomeQuizHistory] error:", err);
      setHasError(true);
      setHistoryLoading(false);
      return [];
    }
  }, [lang]);
  
  const extractLatest = (userQuizHistory: QuizHistory[]) => {
    if (userQuizHistory.length > 0) {
      const lastItem = userQuizHistory[userQuizHistory.length - 1];
      setPaginateModel(new PaginateModel({ sortId: lastItem.sortCreatedId }));
    }
  };

  const processQuizHistoryPaginate = (userQuizHistory: QuizHistory[]) => {
    const oldQuizHistoryIds = quizHistoryData.map((e) => e.poolsId);
    const newQuizHistory = [...quizHistoryData];

    for (const quiz of userQuizHistory) {
      if (!oldQuizHistoryIds.includes(quiz.poolsId)) {
        newQuizHistory.push(quiz);
      }
    }

    setQuizHistoryData(newQuizHistory);
  };


  useEffect(() => {
    if (!userData) return;
    demandQuizHistoryData(async ({ get, set }) => {
      setHasError(false);
      const quizHistories = await fetchQuizHistory(userData, 10, new PaginateModel());
      extractLatest(quizHistories);
      set(quizHistories);
      setFirstLoaded(true);
    });
  }, [demandQuizHistoryData, userData]);


  const callPaginate = async () => {
    if (!userData || quizHistoryData.length <= 0 || isRefreshing) return;
    setHistoryLoading(true);
    const quizHistories = await fetchQuizHistory(userData, 20, paginateModel);
    setHistoryLoading(false);
    if (quizHistories.length > 0) {
      extractLatest(quizHistories);
      processQuizHistoryPaginate(quizHistories);
    }
  };
  const refreshData = async () => {
    if (!userData || isRefreshing) return;
    try {
      setIsRefreshing(true);
      const quizHistories = await fetchQuizHistory(userData, 10, new PaginateModel());
      setIsRefreshing(false);
      if (quizHistories.length > 0) {
        extractLatest(quizHistories);
        setQuizHistoryData(quizHistories);
      }
    } catch (error) {
      console.error('Error fetching data:', error);
      setIsRefreshing(false);
    }
  };

// Single mutually-exclusive view state (data > loading > error > empty).
const viewState = useViewState({
  hasData: quizHistoryData.length > 0,
  loading: isRefreshing,
  error: hasError,
  ready: firstLoaded,
  onStateChange,
});

  // ── Search (SearchViewer): local filter of the loaded history + server fetch_user_quiz_history ──
  // Hooks MUST run before the early return below — otherwise hook order varies (React #310).
  const [searchId, searchOps, isSearchOpen] = useSearchController();
  const [searchResults, setSearchResults] = useState<SearchResult<QuizHistory>[]>([]);

  const queryHistory = useCallback(
    async (cursor: PaginateModel | undefined, text: string): Promise<{ data: QuizHistory[]; cursor?: PaginateModel }> => {
      if (!userData) return { data: [] };
      const after = cursor ?? new PaginateModel();
      const { data, error } = await supabaseBrowser.rpc('fetch_user_quiz_history', {
        p_locale: lang,
        p_limit_by: 20,
        p_after_histories: after.toJson(),
        p_search_key: text || null,
      });
      if (error || !data) return { data: [] };
      const rows = (data as BackendQuizHistory[]).map((row) => new QuizHistory(row));
      const last = rows[rows.length - 1];
      return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
    },
    [userData, lang],
  );

  if(!firstLoaded && quizHistoryData.length <= 0)return null;

  const handleQuizClick = (quiz: QuizHistory) => {
    searchOps.close(); // drop the search sheet when a result is opened (no-op if search isn't open)
    nav.push('quiz_result_page',{poolsId: quiz.poolsId});
  };

  const searchIcon = (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <circle cx="11" cy="11" r="7" /><path d="M21 21l-4.3-4.3" />
    </svg>
  );

  return (
    <div className={styles.historyContainer}>

      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '16px' }}>
        <h2 ref={pinnedRef} className={`${applyTheme(styles, 'historyTitle')}`} style={{ margin: 0 }}>
          {t('home_history_title')}
        </h2>
        <div style={{ display: 'flex', alignItems: 'center', gap: '2px' }}>
        <button
          onClick={searchOps.open}
          className={`${applyTheme(styles, 'refreshIcon')}`}
          style={{ background: 'none', border: 'none', cursor: 'pointer', padding: '8px', display: 'flex', alignItems: 'center', justifyContent: 'center' }}
          aria-label={t('search_text')}
        >
          {searchIcon}
        </button>
        <button
          onClick={() => refreshData()}
          className={`${applyTheme(styles, 'refreshIcon')}`}
          style={{
            background: 'none',
            border: 'none',
            cursor: isRefreshing ? 'default' : 'pointer',
            padding: '8px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            opacity: isRefreshing ? 0.6 : 1
          }}
          aria-label="Refresh history"
          disabled={isRefreshing}
        >
          {isRefreshing ? (
            <span className={`${applyTheme(styles, 'refreshSpinner')}`}></span>
          ) : (
            <svg
              width="20"
              height="20"
              viewBox="0 0 24 24"
              fill="none"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M21.5 2v6h-6M2.5 22v-6h6M2 11.5a10 10 0 0 1 18.8-4.3M22 12.5a10 10 0 0 1-18.8 4.2" />
            </svg>
          )}
        </button>
        </div>
      </div>

      <div className={styles.historyList}>
        {quizHistoryData.map((quiz, index) => (
          <QuizHistoryRow key={index} quiz={quiz} onClick={() => handleQuizClick(quiz)} />
        ))}
      </div>

      {/* Exactly one status view at a time (data > loading > error > empty). */}
      {viewState === 'data' ? (
        <>
          <div ref={loaderRef} className={styles.loadMoreSentinel}></div>
          {historyLoading && <div className={styles.moreSpinnerContainer}><span className={styles.moreSpinner}></span></div>}
        </>
      ) : viewState === 'error' ? (
        <span className={`${applyTheme(styles, 'refreshContainer')}`}>{t('error_occurred')} <span role="button" onClick={refreshData} className={`${applyTheme(styles, 'refreshButton')}`}> {t('refresh')} </span></span>
      ) : viewState === 'empty' ? (
        <span className={`${applyTheme(styles, 'refreshContainer')}`}>{t('history_empty')} <span role="button" onClick={refreshData} className={`${applyTheme(styles, 'refreshButton')}`}> {t('refresh')} </span></span>
      ) : null}

      <SearchViewer<QuizHistory, PaginateModel>
        historyRoute="search:quiz-history"
        id={searchId}
        isOpen={isSearchOpen}
        onClose={searchOps.close}
        debounceMs={350}
        minQueryLength={1}
        onInitialData={(text) => {
          if (!text) return quizHistoryData;
          const q = text.toLowerCase();
          return quizHistoryData.filter((h) => h.topicsIdentity.toLowerCase().includes(q));
        }}
        localDataDeps={[quizHistoryData]}
        queryData={queryHistory}
        onRemoveDuplicateBy={(h) => h.poolsId}
        onResult={setSearchResults}
        searchProp={{
          text: t('search_text'),
          textColor: theme === 'light' ? '#000' : '#fff',
          autoFocus: true,
          background: theme === 'light' ? '#f5f5f5' : '#272727',
          padding: { l: '4px', r: '4px', t: '0px', b: '0px' },
        }}
        loadingProp={{ view: <LoadingView text={t('loading')} /> }}
        noResultProp={{ view: <NoResultsView text={t('no_result_text')} /> }}
        errorProp={{ view: <ErrorView text={t('error_occurred')} /> }}
        layoutProp={{
          gapBetweenSearchAndContent: '12px',
          searchBackground: 'var(--bg)',
          maxWidth: '800px',
        }}
        childrenDirection="vertical"
      >
        {searchResults.map((r) => (
          <QuizHistoryRow key={r.data.poolsId} quiz={r.data} onClick={() => handleQuizClick(r.data)} style={{ padding: '0 12px' }} />
        ))}
      </SearchViewer>

    </div>
  );
}
