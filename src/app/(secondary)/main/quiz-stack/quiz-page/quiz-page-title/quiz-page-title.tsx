'use client';

import { EditNoteIcon, QrCodeIcon } from '@/components/Icons/Icons';
import { use, useEffect, useState, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './quiz-page-title.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { BottomViewer, useBottomController } from "@academix-admin/bottom-viewer";
import DialogCancel from '@/components/DialogCancel';
import { TextInput } from '@academix-admin/forms';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { useJoinCodeIntent } from '@/lib/stacks/quiz-intent-stack';
import { UserDisplayQuizTopicModel, BackendUserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import dynamic from 'next/dynamic';
import { useNav, useProvideObject } from "@academix-admin/navigation-stack";
import { Header } from '@academix-admin/header';
import { SearchViewer, Row, Column, useSearchController } from '@academix-admin/search-viewer';
import type { SearchResult } from '@academix-admin/search-viewer';
import { PaginateModel } from '@/models/paginate-model';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { usePublicQuiz } from '@/lib/stacks/public-quiz-stack';
import { useAvailableQuiz } from '@/lib/stacks/available-quiz-stack';
import { OpenQuizCard } from '../public-quiz-topics/public-quiz-topics';
import { TopicCard } from '../available-quiz-topics/available-quiz-topics';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';

function getInitials(text: string): string {
  if (!text) return '?';
  return text.split(' ').map((w) => w.charAt(0).toUpperCase()).slice(0, 2).join('');
}

function formatQuizDate(dateString: string): string {
  const date = new Date(dateString);
  const dateOptions: Intl.DateTimeFormatOptions = { month: 'short', day: 'numeric' };
  const timeOptions: Intl.DateTimeFormatOptions = { hour: 'numeric', minute: '2-digit', hour12: true };
  return `${date.toLocaleDateString('en-US', dateOptions)} at ${date.toLocaleTimeString('en-US', timeOptions).toLowerCase().replace(' ', '')}`;
}

function createSubgroups<T>(list: T[], subgroupLength: number): T[][] {
  const result: T[][] = [];
  const totalGroups = Math.ceil(list.length / subgroupLength);
  for (let i = 0; i < totalGroups; i++) {
    result.push(list.slice(i * subgroupLength, Math.min((i + 1) * subgroupLength, list.length)));
  }
  return result;
}

// Same match fields as every other SearchViewer's onInitialData in this codebase (topic name /
// pool code / challenge name).
function filterLocalQuizzes(list: UserDisplayQuizTopicModel[], text: string): UserDisplayQuizTopicModel[] {
  if (!text) return list;
  const q = text.toLowerCase();
  return list.filter(
    (m) =>
      m.topicsIdentity?.toLowerCase().includes(q) ||
      m.quizPool?.poolsCode?.toLowerCase().includes(q) ||
      m.quizPool?.challengeModel?.challengeIdentity?.toLowerCase().includes(q),
  );
}

const Scanner = dynamic(() => import('@yudiel/react-qr-scanner').then(mod => ({ default: mod.Scanner })), { ssr: false });

export default function QuizPageTitle({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const [bottomViewerId, bottomController, bottomIsOpen] = useBottomController();
  const [scannedQuizPool, setScannedQuizPool] = useState<UserDisplayQuizTopicModel | null>(null);
  const [isActivated, setIsActivated] = useState(false);
  const nav = useNav();
  const { userData } = useUserData();

  // ── Search across quiz topics (SearchViewer: 6 independently-paginating Rows, one per
  //    PublicQuizTopics/AvailableQuizTopics section, aggregated by a Column) ──────────────────
  const [searchId, searchOps, isSearchOpen] = useSearchController();
  const [activeQuiz] = useActiveQuiz(lang);

  // Already-loaded lists (shared demand-state, same source each section's own page component reads)
  // → instant local-cache first paint, exactly like every other SearchViewer's onInitialData.
  const [creatorPublicQuizzes] = usePublicQuiz(lang, 'creator');
  const [personalizedPublicQuizzes] = usePublicQuiz(lang, 'personalized');
  const [publicPublicQuizzes] = usePublicQuiz(lang, 'public');
  const [creatorAvailableQuizzes] = useAvailableQuiz(lang, 'creator');
  const [personalizedAvailableQuizzes] = useAvailableQuiz(lang, 'personalized');
  const [publicAvailableQuizzes] = useAvailableQuiz(lang, 'public');

  const queryPublicQuizzes = useCallback(
    (pType: string) =>
      async (cursor: PaginateModel | undefined, text: string): Promise<{ data: UserDisplayQuizTopicModel[]; cursor?: PaginateModel }> => {
        const after = cursor ?? new PaginateModel();
        const { data, error } = await supabaseBrowser.rpc('fetch_public_quizzes', {
          p_locale: lang,
          p_type: pType,
          p_limit_by: 20,
          p_after_quiz_topics: after.toJson(),
          p_search_key: text || null,
        });
        if (error || !data) return { data: [] };
        const rows = (data as BackendUserDisplayQuizTopicModel[]).map((r) => new UserDisplayQuizTopicModel(r));
        const last = rows[rows.length - 1];
        return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
      },
    [lang],
  );

  const queryAvailableQuizzes = useCallback(
    (pType: string) =>
      async (cursor: PaginateModel | undefined, text: string): Promise<{ data: UserDisplayQuizTopicModel[]; cursor?: PaginateModel }> => {
        const after = cursor ?? new PaginateModel();
        const { data, error } = await supabaseBrowser.rpc('fetch_available_quizzes', {
          p_locale: lang,
          p_type: pType,
          p_limit_by: 20,
          p_after_quiz_topics: after.toJson(),
          p_search_key: text || null,
        });
        if (error || !data) return { data: [] };
        const rows = (data as BackendUserDisplayQuizTopicModel[]).map((r) => new UserDisplayQuizTopicModel(r));
        const last = rows[rows.length - 1];
        return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
      },
    [lang],
  );

  // Mirrors PublicQuizTopics's own handleTopicClick — no activeQuiz guard there either.
  const handlePublicResultClick = useCallback(
    (topic: UserDisplayQuizTopicModel, pType: string) => {
      nav.provideObject(
        'getQuizByPoolsId',
        () => (poolsId: string) => (poolsId === topic.quizPool?.poolsId ? topic : undefined),
        { global: true, scope: 'quiz-topics' },
      );
      nav.push('quiz_commitment', { poolsId: topic.quizPool?.poolsId, action: pType });
      searchOps.close();
    },
    [nav, searchOps],
  );

  // Mirrors AvailableQuizTopics's own handleTopicClick, guard included.
  const handleAvailableResultClick = useCallback(
    (topic: UserDisplayQuizTopicModel, pType: string) => {
      if (activeQuiz) return;
      nav.provideObject(
        'getQuizByTopicsId',
        () => (topicsId: string) => (topicsId === topic.topicsId ? topic : undefined),
        { global: true, scope: 'quiz-topics' },
      );
      nav.push('quiz_challenge', { topicsId: topic.topicsId, pType });
      searchOps.close();
    },
    [nav, searchOps, activeQuiz],
  );

  const searchIcon = (
    <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <circle cx="11" cy="11" r="7" /><path d="M21 21l-4.3-4.3" />
    </svg>
  );

  useEffect(() => {
    if (!userData?.usersId) return;
    
    const fetchActivationStatus = async () => {
      try {
        // No p_user_id — forced to auth.uid() server-side (see roles-page for the reasoning).
        const { data, error } = await supabaseBrowser.rpc("fetch_user_activation_status", {});

        if (error) {
          console.error("[QuizPageTitle] activation status error:", error);
          return;
        }

        setIsActivated(data === true);
      } catch (err) {
        console.error("[QuizPageTitle] fetch error:", err);
      }
    };

    fetchActivationStatus();
  }, [userData?.usersId]);
  useEffect(() => {
    if (!scannedQuizPool) return;
    nav.provideObject(
      'getActiveQuiz',
      () => scannedQuizPool,
      { global: true, scope: 'quiz-topics' }
    );

    nav.provideObject(
      'getCodeQuiz',
      () => scannedQuizPool,
      { global: true, scope: 'quiz-topics' }
    );
  }, [scannedQuizPool, nav]);

  const handleDisplayClose = () => {
    bottomController.close();
  };

  useEffect(() => {
    onStateChange?.("data");
  }, []);

  const handleQuizClick = () => {
    // Academix Engine: open the role-gated contribution hub (server enforces via assert_can_contribute).
    nav.push('contribution_page');
  };

  const handleAddClick = () => {
    bottomController.open();
  };

  // 5.4g: Join with a code from Home opens this sheet on the Quiz tab, once.
  const [joinCode, setJoinCode] = useJoinCodeIntent();
  useEffect(() => {
    if (!joinCode) return;
    setJoinCode(false);
    bottomController.open();
  }, [joinCode]);


  return (
    <>
      <Header
        variant="title"
        theme={theme}
        title={t('explore_text')}
        description={t('curated_quizzes')}
        actions={[
          // Search sits at the END of the icon list on the quiz page.
          {
            icon: searchIcon,
            onClick: searchOps.open,
            ariaLabel: t('search_text'),
            title: t('search_text'),
          },
        ]}
      />

      {/* The tab's two other actions, named (ACADEMIX_PLAN 5.4b, 21 Dec). They were icons with no
          words in the header (a "Q", a "+", and a "P" that did nothing at all and is gone). */}
      <div className={styles.quickActions}>
        {isActivated && (
          <button type="button" className={styles.quickAction} onClick={handleAddClick}>
            <QrCodeIcon size={18} />
            {t('quiz_action_join')}
          </button>
        )}
        {/* 5.4e (owner, 22 Dec): only someone whose role can contribute or review sees Make questions, as the app; the server
            computes it (get_user_record, as assert_can_contribute), so a blocked contributor loses it too. */}
        {(userData?.usersRole?.rolesCanContribute || userData?.usersRole?.rolesCanReview) && (
          <button type="button" className={styles.quickAction} onClick={handleQuizClick}>
            <EditNoteIcon size={18} />
            {t('quiz_action_make')}
          </button>
        )}
      </div>

      <BottomViewer
        historyRoute="quiz-page-menu"
        id={bottomViewerId}
        isOpen={bottomIsOpen}
        onClose={handleDisplayClose}
        cancelButton={{
          position: "right",
          onClick: handleDisplayClose,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
          maxWidth: '800px',
          maxHeight: '90dvh',
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <QuizJoinContent theme={theme} t={t} onClose={handleDisplayClose} scannedQuizPool={scannedQuizPool} setScannedQuizPool={setScannedQuizPool} />
      </BottomViewer>

      <SearchViewer
        historyRoute="search:quizzes"
        id={searchId}
        isOpen={isSearchOpen}
        onClose={searchOps.close}
        debounceMs={350}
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
        <Column>
          <QuizSearchSection
            title={t('followed_creator')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(creatorPublicQuizzes, text)}
            localDataDeps={[creatorPublicQuizzes]}
            queryData={queryPublicQuizzes('creator')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {results.map((topic) => (
                  <OpenQuizCard
                    key={topic.topicsId}
                    topic={topic}
                    length={results.length}
                    getInitials={getInitials}
                    onClick={() => handlePublicResultClick(topic, 'creator')}
                  />
                ))}
              </div>
            )}
          />
          <QuizSearchSection
            title={t('discovered_interest')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(personalizedPublicQuizzes, text)}
            localDataDeps={[personalizedPublicQuizzes]}
            queryData={queryPublicQuizzes('personalized')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {results.map((topic) => (
                  <OpenQuizCard
                    key={topic.topicsId}
                    topic={topic}
                    length={results.length}
                    getInitials={getInitials}
                    onClick={() => handlePublicResultClick(topic, 'personalized')}
                  />
                ))}
              </div>
            )}
          />
          <QuizSearchSection
            title={t('active_suggestions')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(publicPublicQuizzes, text)}
            localDataDeps={[publicPublicQuizzes]}
            queryData={queryPublicQuizzes('public')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {results.map((topic) => (
                  <OpenQuizCard
                    key={topic.topicsId}
                    topic={topic}
                    length={results.length}
                    getInitials={getInitials}
                    onClick={() => handlePublicResultClick(topic, 'public')}
                  />
                ))}
              </div>
            )}
          />
          <QuizSearchSection
            title={t('favourite_contributors')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(creatorAvailableQuizzes, text)}
            localDataDeps={[creatorAvailableQuizzes]}
            queryData={queryAvailableQuizzes('creator')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {createSubgroups(results, 2).map((pair, i) => (
                  <div className={styles.searchColumn} key={i}>
                    {pair.map((topic) => (
                      <TopicCard
                        key={topic.topicsId}
                        topic={topic}
                        theme={theme}
                        getInitials={getInitials}
                        formatDate={formatQuizDate}
                        onClick={() => handleAvailableResultClick(topic, 'creator')}
                      />
                    ))}
                  </div>
                ))}
              </div>
            )}
          />
          <QuizSearchSection
            title={t('just_for_you')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(personalizedAvailableQuizzes, text)}
            localDataDeps={[personalizedAvailableQuizzes]}
            queryData={queryAvailableQuizzes('personalized')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {createSubgroups(results, 2).map((pair, i) => (
                  <div className={styles.searchColumn} key={i}>
                    {pair.map((topic) => (
                      <TopicCard
                        key={topic.topicsId}
                        topic={topic}
                        theme={theme}
                        getInitials={getInitials}
                        formatDate={formatQuizDate}
                        onClick={() => handleAvailableResultClick(topic, 'personalized')}
                      />
                    ))}
                  </div>
                ))}
              </div>
            )}
          />
          <QuizSearchSection
            title={t('might_interest_you')}
            theme={theme}
            onInitialData={(text) => filterLocalQuizzes(publicAvailableQuizzes, text)}
            localDataDeps={[publicAvailableQuizzes]}
            queryData={queryAvailableQuizzes('public')}
            renderResults={(results) => (
              <div className={styles.searchRow}>
                {createSubgroups(results, 2).map((pair, i) => (
                  <div className={styles.searchColumn} key={i}>
                    {pair.map((topic) => (
                      <TopicCard
                        key={topic.topicsId}
                        topic={topic}
                        theme={theme}
                        getInitials={getInitials}
                        formatDate={formatQuizDate}
                        onClick={() => handleAvailableResultClick(topic, 'public')}
                      />
                    ))}
                  </div>
                ))}
              </div>
            )}
          />
        </Column>
      </SearchViewer>
    </>
  );
}

// One titled, independently-paginating horizontal shelf inside the search Column — mirrors
// PublicQuizTopics/AvailableQuizTopics's own section title, one per pType. Results render with the
// EXACT same card component the normal (non-search) page uses for that section (OpenQuizCard /
// TopicCard) via `renderResults`, so the search UI is never a different look from the real list.
// Stays hidden (but mounted, so its Row keeps searching/reporting state) until it actually has
// results, so an empty section never shows a bare title with nothing under it.
function QuizSearchSection({
  title,
  theme,
  onInitialData,
  localDataDeps,
  queryData,
  renderResults,
}: {
  title: string;
  theme: string;
  onInitialData: (text: string) => UserDisplayQuizTopicModel[];
  localDataDeps: React.DependencyList;
  queryData: (cursor: PaginateModel | undefined, text: string, signal?: AbortSignal) => Promise<{ data: UserDisplayQuizTopicModel[]; cursor?: PaginateModel }>;
  renderResults: (results: UserDisplayQuizTopicModel[]) => React.ReactNode;
}) {
  const [results, setResults] = useState<SearchResult<UserDisplayQuizTopicModel>[]>([]);
  const hasResults = results.length > 0;

  return (
    // 16px horizontal padding to align with the search bar's own 16px margin (search-viewer's
    // `.search-viewer-search` CSS) -- the same convention every other SearchViewer in this codebase
    // applies to its result items (e.g. rewards-friends.tsx's `padding: '0 16px'`).
    <div style={{ display: hasResults ? undefined : 'none', padding: '0 16px' }}>
      <div
        style={{
          fontSize: '15px',
          fontWeight: 600,
          color: theme === 'light' ? '#111' : '#f0f0f0',
          padding: '4px 0 0',
        }}
      >
        {title}
      </div>
      <Row<UserDisplayQuizTopicModel, PaginateModel>
        onInitialData={onInitialData}
        localDataDeps={localDataDeps}
        queryData={queryData}
        onRemoveDuplicateBy={(m) => m.topicsId}
        onResult={setResults}
      >
        {({ results }) => renderResults(results.map((r) => r.data))}
      </Row>
    </div>
  );
}

function QuizJoinContent({ theme, t, onClose, scannedQuizPool, setScannedQuizPool }: {
  theme: string;
  t: any;
  onClose: () => void;
  scannedQuizPool: UserDisplayQuizTopicModel | null;
  setScannedQuizPool: (quiz: UserDisplayQuizTopicModel | null) => void;
}) {
  const { applyTheme } = useTheme();
  const [activeTab, setActiveTab] = useState(0);
  const [code, setCode] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(false);
  const { userData } = useUserData();
  const { lang } = useLanguage();
  const nav = useNav();

  const handleCodeSubmit = async (submittedCode: string) => {
    if (!userData || !submittedCode || submittedCode.length === 0) return;

    setLoading(true);
    setError(false);

    try {

      const { data, error: rpcError } = await supabaseBrowser.rpc("get_public_auth_quiz_pool", {
        p_locale: lang ?? "",
        p_pool_auth_code: submittedCode.toUpperCase()
      });

      if (rpcError || data?.error) {
        setError(true);
        setCode('');
        return;
      }

      if (data?.status && data?.quiz_pool) {
        const quizPool = new UserDisplayQuizTopicModel(data.quiz_pool);
        const memberStatus = data?.is_member === true;

        setScannedQuizPool(quizPool);

        nav.push('quiz_commitment', {
          poolsId: quizPool?.quizPool?.poolsId,
          action: memberStatus ? 'active' : 'code'
        });
        onClose();
      } else {
        setError(true);
        setCode('');
      }
    } catch (err) {
      console.error('Error submitting code:', err);
      setError(true);
      setCode('');
    } finally {
      setLoading(false);
    }
  };

  const handleKeyPress = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Enter' && code.length > 0) {
      handleCodeSubmit(code);
    }
  };

  const handleScanResult = (result: any) => {
    if (result?.[0]?.rawValue) {
      handleCodeSubmit(result[0].rawValue);
    }
  };

  const handleError = (err: any) => {
    console.error('QR Scanner error:', err);
  };

  useEffect(() => {
    if (code.length === 9) {
      handleCodeSubmit(code);
    }
  }, [code]);

  return (
    <div className={`${applyTheme(styles, 'joinContainer')}`}>
      <div className={`${applyTheme(styles, 'joinHeader')}`}>
        <h2 className={`${applyTheme(styles, 'joinTitle')}`}>
          {t('join_quiz_pool')}
        </h2>
      </div>

      {loading && (
        <div className={styles.joinContent}>
          <div className={`${applyTheme(styles, 'loadingText')}`}>{t('loading')}</div>
        </div>
      )}

      {error && (
        <div className={styles.errorContainer}>
          <p className={`${applyTheme(styles, 'errorText')}`}>{t('no_result_text')}</p>
          <button onClick={() => setError(false)} className={`${applyTheme(styles, 'errorButton')}`}>
            {t('continue')}
          </button>
        </div>
      )}

      {!loading && !error && (
        <>
          <div className={styles.joinContent}>
            {activeTab === 0 ? (
              <div className={styles.cameraContainer}>
                <div className={`${applyTheme(styles, 'cameraBox')}`}>
                  {Scanner && (
                    <Scanner
                      onScan={handleScanResult}
                      onError={handleError}
                      styles={{
                        container: { width: '100%', height: '100%' }
                      }}
                    />
                  )}
                </div>
              </div>
            ) : (
              <div className={styles.codeContainer}>
                <div className={`${applyTheme(styles, 'codeLabel')}`}>
                  {t('code_placeholder')}
                </div>
                <TextInput
                  value={code}
                  onChange={(v) => setCode(v)}
                  onKeyPress={handleKeyPress}
                  transform="uppercase"
                  maxLength={9}
                  hint="XXXXXXXXX"
                  autoFocus
                  counter
                  classNames={{
                    root: styles.textInputRoot,
                    field: styles.codeInputWrapper,
                    input: applyTheme(styles, 'codeInput'),
                    counter: applyTheme(styles, 'codeCounter'),
                  }}
                />
              </div>
            )}
          </div>

          <div className={`${applyTheme(styles, 'tabSwitcher')}`}>
            <div className={`${applyTheme(styles, 'tabContainer')}`}>
              <button
                onClick={() => setActiveTab(0)}
                className={`${applyTheme(styles, 'tabButton')} ${activeTab === 0 ? applyTheme(styles, 'tabButton_active') : styles.tabButton_inactive}`}
              >
                {t('qr_code')}
              </button>
              <button
                onClick={() => setActiveTab(1)}
                className={`${applyTheme(styles, 'tabButton')} ${activeTab === 1 ? applyTheme(styles, 'tabButton_active') : styles.tabButton_inactive}`}
              >
                {t('enter_text')}
              </button>
            </div>
          </div>
        </>
      )}
    </div>
  );
}
