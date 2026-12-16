'use client';

import { useEffect, useState, useRef, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './redeem-codes.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav, usePageLifecycle, useInfiniteScrollObserver } from '@academix-admin/navigation-stack';
import { capitalizeWords } from '@/utils/textUtils';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import { BackendRedeemCodeModel } from '@/models/redeem-code-model';
import { RedeemCodeModel } from '@/models/redeem-code-model';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useViewState } from '@/hooks/use-view-state';

import { useDemandState } from '@academix-admin/state-stack';
import { PaginateModel } from '@/models/paginate-model';
import { StateStack } from '@academix-admin/state-stack';
import { useRedeemCodeModel } from '@/lib/stacks/redeem-code-stack';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { Header } from '@academix-admin/header';
import { SearchViewer, useSearchController } from '@academix-admin/search-viewer';
import type { SearchResult } from '@academix-admin/search-viewer';


const RedeemCodeCard: React.FC<{ redeemCode: RedeemCodeModel }> = ({ redeemCode }) => {
  const { t, lang } = useLanguage();
  const { theme } = useTheme();
  const { showToast, ToastComponent } = useTopViewer();

  const handleCopy = async (code: RedeemCodeModel) => {
    try {
      await copyToClipboard(code.redeemCodeValue);
      showToast(t('code_copied') || 'Code copied to clipboard', 'success');
    } catch (err) {
      console.error('Failed to copy:', err);
      showToast(t('copy_failed') || 'Failed to copy code', 'error');
    }
  };

  const formatExpiryDate = (expiry: string | null | undefined) => {
    if (!expiry) return null;
    try {
      const date = new Date(expiry);
      return date.toLocaleDateString(lang, {
        year: 'numeric',
        month: 'short',
        day: 'numeric'
      });
    } catch {
      return expiry;
    }
  };

  const expiryText = formatExpiryDate(redeemCode.redeemCodeExpires);

  // Build rules text based on the conditions
  const buildRulesText = () => {
    const rules = [];

    if (redeemCode.redeemCodeTop) rules.push(t('top_text'));
    if (redeemCode.redeemCodeMid) rules.push(t('mid_text'));
    if (redeemCode.redeemCodeBot) rules.push(t('bot_text'));
    if (redeemCode.redeemCodeRank1) rules.push(t('first_rank'));
    if (redeemCode.redeemCodeRank2) rules.push(t('second_rank'));
    if (redeemCode.redeemCodeRank3) rules.push(t('third_rank'));

    if (rules.length === 0) return null;

    return (
      <div className={styles.rulesRow}>
        <span className={styles.rulesLabel}>{t('rules_text')}:</span>
        <span className={styles.rulesValue}>{rules.join(', ')}</span>
      </div>
    );
  };

  const rulesElement = buildRulesText();
  const hasRules = rulesElement !== null;

  return (
    <div className={styles.redeemCodeCard} role="group" aria-labelledby={`redeemCode-${redeemCode.redeemCodeId}`}>
      <ToastComponent />
      {/* Main Card Content */}
      <div className={styles.cardContent}>
        {/* Header with code and copy button */}
        <div className={styles.cardHeader}>
          <div className={styles.codeSection}>
            <h3 id={`redeemCode-${redeemCode.redeemCodeId}`} className={styles.redeemCodeValue}>
              {redeemCode.redeemCodeValue}
            </h3>
            <button
              className={styles.copyButton}
              onClick={() => handleCopy(redeemCode)}
              aria-label={`Copy code ${redeemCode.redeemCodeValue}`}
            >
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none">
                <rect x="9" y="9" width="9" height="9" stroke="currentColor" strokeWidth="1.6" rx="1" />
                <rect x="4.5" y="4.5" width="9" height="9" stroke="currentColor" strokeWidth="1.2" rx="1" />
              </svg>
            </button>
          </div>
        </div>

        {/* Amount section with icon */}
        <div className={styles.amountSection}>
          <div className={styles.amountContent}>
            <div className={styles.currencyIcon}>
              <svg width="24" height="24" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.41 0-8-3.59-8-8s3.59-8 8-8 8 3.59 8 8-3.59 8-8 8zm.31-8.86c-1.77-.45-2.34-.94-2.34-1.67 0-.84.79-1.43 2.1-1.43 1.38 0 1.9.66 1.94 1.64h1.71c-.05-1.34-.87-2.57-2.49-2.97V5H10.9v1.69c-1.51.32-2.72 1.3-2.72 2.81 0 1.79 1.49 2.69 3.66 3.21 1.95.46 2.34 1.15 2.34 1.87 0 .53-.39 1.39-2.1 1.39-1.6 0-2.23-.72-2.32-1.64H8.32c.1 1.7 1.36 2.66 2.86 2.97V19h2.34v-1.67c1.52-.29 2.72-1.16 2.72-2.82 0-1.47-1.09-2.49-3.93-3.16z" />
              </svg>
            </div>
            <span className={styles.amountText}>{redeemCode.redeemCodeAmount}</span>
          </div>
        </div>

        {/* Footer with rules and expiry */}
        <div className={styles.cardFooter}>
          {hasRules && rulesElement}
          {hasRules && expiryText && <div className={styles.separator} />}
          {expiryText && (
            <div className={styles.expiryRow}>
              <span className={styles.expiryText}>
                {t('expires_text', { date: expiryText })}
              </span>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

export default function RedeemCodes() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_redeem_codes'));
  const { userData, userData$ } = useUserData();
  const loaderRef = useInfiniteScrollObserver({ onLoadMore: () => callPaginate() });

  const [paginateModel, setPaginateModel] = useState<PaginateModel>(new PaginateModel());
  const [fetchLoading, setFetchLoading] = useState(false);
  const [error, setError] = useState('');
  const [empty, setEmpty] = useState(false);


  const [redeemCodes, demandRedeemCodes, setRedeemCodes] = useRedeemCodeModel(lang);
  const [isRefreshing, setIsRefreshing] = useState(false);



  const fetchRedeemCodes = useCallback(async (userData: UserData, limitBy: number, paginateModel: PaginateModel): Promise<RedeemCodeModel[]> => {
    if (!userData) return [];

    try {


      const { data, error } = await supabaseBrowser.rpc("get_users_redeem_code", {
        p_locale: lang,
        p_limit_by: limitBy,
        p_after_codes: paginateModel.toJson(),
      });

      if (error) {
        console.error("[RedeemCodes] error:", error);
        setError(t('error_occurred'));
        return [];
      }
      setError('');
      return (data || []).map((row: BackendRedeemCodeModel) => new RedeemCodeModel(row));
    } catch (err) {
      console.error("[RedeemCodes] error:", err);
      setError(t('error_occurred'));
      return [];
    }
  }, [lang]);

  const extractLatest = (userRedeemCodes: RedeemCodeModel[]) => {
    if (userRedeemCodes.length > 0) {
      const lastItem = userRedeemCodes[userRedeemCodes.length - 1];
      setPaginateModel(new PaginateModel({ sortId: lastItem.sortCreatedId }));
    }
  };

  const processRedeemCodesPaginate = (userRedeemCodes: RedeemCodeModel[]) => {
    const oldRedeemCodesIds = redeemCodes.map((e) => e.redeemCodeId);
    const newRedeemCodes = [...redeemCodes];

    for (const friend of userRedeemCodes) {
      if (!oldRedeemCodesIds.includes(friend.redeemCodeId)) {
        newRedeemCodes.push(friend);
      }
    }

    setRedeemCodes(newRedeemCodes);
  };


  // useEffect(() => {
  //   demandRedeemCodes(async ({ get, set }) => {
  //     if (!userData || redeemCodes.length > 0) return;
  //     setFetchLoading(true);
  //     const redeemCodesModel = await fetchRedeemCodes(userData, 10, new PaginateModel());
  //     extractLatest(redeemCodesModel);
  //     set(redeemCodesModel);
  //     setEmpty(redeemCodesModel.length === 0);
  //     setFetchLoading(false);
  //   });
  // }, [demandRedeemCodes]);


  const callPaginate = async () => {
    if (!userData || redeemCodes.length <= 0) return;
    setFetchLoading(true);
    const redeemCodesModel = await fetchRedeemCodes(userData, 20, paginateModel);
    setFetchLoading(false);
    if (redeemCodesModel.length > 0) {
      extractLatest(redeemCodesModel);
      processRedeemCodesPaginate(redeemCodesModel);
    }
  };

  const refreshData = useCallback(async () => {
    if (!userData || isRefreshing) return;
    setIsRefreshing(true);
    const redeemCodesModel = await fetchRedeemCodes(userData, 10, new PaginateModel());
    setIsRefreshing(false);
    setEmpty(redeemCodesModel.length === 0);
    if (redeemCodesModel.length > 0) {
      extractLatest(redeemCodesModel);
      setRedeemCodes(redeemCodesModel);
    }
  }, [userData, fetchRedeemCodes, setRedeemCodes, isRefreshing]);

  // Page lifecycle - refresh on enter
  usePageLifecycle(nav, {
    onEnter: () => {
      demandRedeemCodes(async ({ get, set }) => {
        if (!userData || redeemCodes.length > 0) return;
        setFetchLoading(true);
        const redeemCodesModel = await fetchRedeemCodes(userData, 10, new PaginateModel());
        extractLatest(redeemCodesModel);
        set(redeemCodesModel);
        setEmpty(redeemCodesModel.length === 0);
        setFetchLoading(false);
      });
    },
    onResume: () => {
      refreshData();
    }
  }, [refreshData]);

  /**
   * Clear the flow scope on the navigation LIFECYCLE, not inside goBack().
   *
   * goBack() is only the in-app back button. Browser Back, the edge-swipe and a nav-bar reselect
   * never call it, so the scope survived every one of those exits -- and because state-stack
   * persists this scope to IndexedDB, the stale values came back on the NEXT load rather than
   * immediately, far from the exit that should have cleared them.
   *
   * See ACADEMIX_PLAN §3b: anything whose lifetime is "this page/flow" belongs on the lifecycle,
   * never in a click handler that the common exit paths skip.
   */
  usePageLifecycle(nav, {
    onExit: () => { StateStack.core.clearScope('redeem_code_flow'); },
  });

  const goBack = async () => {
    await nav.pop();
  };

  // ── Search (SearchViewer): local filter of loaded codes + server get_users_redeem_code ──
  const [searchId, searchOps, isSearchOpen] = useSearchController();
  const [searchResults, setSearchResults] = useState<SearchResult<RedeemCodeModel>[]>([]);

  const queryRedeemCodes = useCallback(
    async (cursor: PaginateModel | undefined, text: string): Promise<{ data: RedeemCodeModel[]; cursor?: PaginateModel }> => {
      if (!userData) return { data: [] };
      const after = cursor ?? new PaginateModel();
      const { data, error } = await supabaseBrowser.rpc('get_users_redeem_code', {
        p_locale: lang,
        p_limit_by: 20,
        p_after_codes: after.toJson(),
        p_search_key: text || null,
      });
      if (error || !data) return { data: [] };
      const rows = (data as BackendRedeemCodeModel[]).map((row) => new RedeemCodeModel(row));
      const last = rows[rows.length - 1];
      return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
    },
    [userData, lang],
  );

  // Single mutually-exclusive view state (data > loading > error > empty).
  const viewState = useViewState({
    hasData: redeemCodes.length > 0,
    loading: fetchLoading,
    error: !!error,
    ready: empty || !!error,
  });

  return (
    <main className={applyTheme(styles, 'container')}>
      <Header
        title={t('redeem_codes')}
        theme={theme}
        onBack={goBack}
        actions={[
          {
            key: 'search',
            icon: (
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <circle cx="11" cy="11" r="7" /><path d="M21 21l-4.3-4.3" />
              </svg>
            ),
            onClick: searchOps.open,
            ariaLabel: t('search_text'),
          },
          {
            icon: (
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M21.5 2v6h-6M2.5 22v-6h6M2 11.5a10 10 0 0 1 18.8-4.3M22 12.5a10 10 0 0 1-18.8 4.2" />
              </svg>
            ),
            onClick: refreshData,
            loading: isRefreshing,
            ariaLabel: 'Refresh',
          },
          {
            icon: (
              <svg width="22" height="22" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
                <path d="M20 12V22H4V12" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
                <path d="M22 7H2V12H22V7Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
                <path d="M12 22V7" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
                <path d="M12 7H7.5C6.83696 7 6.20107 6.73661 5.73223 6.26777C5.26339 5.79893 5 5.16304 5 4.5C5 3.83696 5.26339 3.20107 5.73223 2.73223C6.20107 2.26339 6.83696 2 7.5 2C11 2 12 7 12 7Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
                <path d="M12 7H16.5C17.163 7 17.7989 6.73661 18.2678 6.26777C18.7366 5.79893 19 5.16304 19 4.5C19 3.83696 18.7366 3.20107 18.2678 2.73223C17.7989 2.26339 17.163 2 16.5 2C13 2 12 7 12 7Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            ),
            onClick: () => nav.push('giveback_page'),
            ariaLabel: 'Give backs',
          },
        ]}
      />

      <div className={styles.content}>
        {/* Exactly one status view at a time (data > loading > error > empty). */}
        {viewState === 'loading' && <LoadingView />}
        {viewState === 'error' && (
          <ErrorView
            text={error || t('error_occurred')}
            buttonText={t('try_again')}
            onButtonClick={refreshData}
          />
        )}
        {viewState === 'empty' && (
          <NoResultsView
            text={t('no_result_text')}
            buttonText={t('try_again')}
            onButtonClick={refreshData}
          />
        )}

        {redeemCodes.map((redeemCode) => (
          <RedeemCodeCard key={redeemCode.redeemCodeId} redeemCode={redeemCode} />
        ))}
        {redeemCodes.length > 0 && <div ref={loaderRef} className={styles.loadMoreSentinel}></div>}
      </div>

      <SearchViewer<RedeemCodeModel, PaginateModel>
        historyRoute="search:redeem-codes"
        id={searchId}
        isOpen={isSearchOpen}
        onClose={searchOps.close}
        debounceMs={350}
        minQueryLength={1}
        onInitialData={(text) => {
          if (!text) return redeemCodes;
          const q = text.toLowerCase();
          return redeemCodes.filter(
            (c) => (c.redeemCodeValue || '').toLowerCase().includes(q) || String(c.redeemCodeAmount).includes(q),
          );
        }}
        localDataDeps={[redeemCodes]}
        queryData={queryRedeemCodes}
        onRemoveDuplicateBy={(c) => c.redeemCodeId}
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
          searchBackground: theme === 'light' ? '#fff' : '#121212',
          maxWidth: '800px',
        }}
        childrenDirection="vertical"
      >
        {searchResults.map((r) => (
          <RedeemCodeCard key={r.data.redeemCodeId} redeemCode={r.data} />
        ))}
      </SearchViewer>
    </main>
  );
}

