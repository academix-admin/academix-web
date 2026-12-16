'use client';

import { useEffect, useState, useRef, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './giveback-page.module.css';
import { TextInput } from '@academix-admin/forms';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav, useInfiniteScrollObserver, usePageLifecycle } from "@academix-admin/navigation-stack";
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import { BackendGiveBackModel, GiveBackModel } from '@/models/redeem-code-model';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useViewState } from '@/hooks/use-view-state';
import { PaginateModel } from '@/models/paginate-model';
import { StateStack } from '@academix-admin/state-stack';
import { useGiveBackModel } from '@/lib/stacks/redeem-code-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { Header } from '@academix-admin/header';
import { SearchViewer, useSearchController } from '@academix-admin/search-viewer';
import type { SearchResult } from '@academix-admin/search-viewer';

type Tab = 'unclaimed' | 'claimed';

// ── Card ─────────────────────────────────────────────────────────────────────

const GiveBackCard: React.FC<{
  giveBack: GiveBackModel;
  onClaim: (giveBack: GiveBackModel) => void;
  claiming: boolean;
  passwordMode: boolean;
  passwordValue: string;
  onPasswordChange: (value: string) => void;
  onPasswordCancel: () => void;
  onPasswordSubmit: () => void;
  showPassword: boolean;
  onTogglePasswordVisibility: () => void;
  passwordSaving: boolean;
}> = ({
  giveBack,
  onClaim,
  claiming,
  passwordMode,
  passwordValue,
  onPasswordChange,
  onPasswordCancel,
  onPasswordSubmit,
  showPassword,
  onTogglePasswordVisibility,
  passwordSaving,
}) => {
  const { t, lang } = useLanguage();
  const { theme, applyTheme } = useTheme();
  const { showToast, ToastComponent } = useTopViewer();

  const handleCopy = async () => {
    try {
      await copyToClipboard(giveBack.redeemCodeValue ?? giveBack.giveBackCode);
      showToast(t('code_copied') || 'Code copied to clipboard', 'success');
    } catch (err) {
      console.error('Failed to copy code:', err);
      showToast(t('copy_failed') || 'Failed to copy code', 'error');
    }
  };

  const buildRulesText = () => {
    const rules: string[] = [];
    if (giveBack.giveBackTop) rules.push(t('top_text'));
    if (giveBack.giveBackMid) rules.push(t('mid_text'));
    if (giveBack.giveBackBot) rules.push(t('bot_text'));
    if (giveBack.giveBackRank1) rules.push(t('first_rank'));
    if (giveBack.giveBackRank2) rules.push(t('second_rank'));
    if (giveBack.giveBackRank3) rules.push(t('third_rank'));
    if (rules.length === 0) return null;
    return (
      <div className={styles.rulesRow}>
        <span className={styles.rulesLabel}>{t('rules_text')}:</span>
        <span className={styles.rulesValue}>{rules.join(', ')}</span>
      </div>
    );
  };

  const rulesElement = buildRulesText();

  return (
    <div className={styles.giveBackCard} role="group">
      <ToastComponent />
      <div className={styles.cardContent}>
        {/* Header */}
        <div className={styles.cardHeader}>
          <div className={styles.codeSection}>
            <h3 className={styles.giveBackValue}>
              {giveBack.hasClaimed
                ? (giveBack.redeemCodeValue ?? giveBack.giveBackCode)
                : giveBack.giveBackCode}
            </h3>
            {giveBack.hasClaimed && (
              <button
                className={styles.copyButton}
                onClick={handleCopy}
                aria-label="Copy code"
              >
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none">
                  <rect x="9" y="9" width="9" height="9" stroke="currentColor" strokeWidth="1.6" rx="1" />
                  <rect x="4.5" y="4.5" width="9" height="9" stroke="currentColor" strokeWidth="1.2" rx="1" />
                </svg>
              </button>
            )}
          </div>
        </div>

        {/* Amount */}
        <div className={styles.amountSection}>
          <div className={styles.amountContent}>
            <div className={styles.currencyIcon}>
              <svg width="24" height="24" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.41 0-8-3.59-8-8s3.59-8 8-8 8 3.59 8 8-3.59 8-8 8zm.31-8.86c-1.77-.45-2.34-.94-2.34-1.67 0-.84.79-1.43 2.1-1.43 1.38 0 1.9.66 1.94 1.64h1.71c-.05-1.34-.87-2.57-2.49-2.97V5H10.9v1.69c-1.51.32-2.72 1.3-2.72 2.81 0 1.79 1.49 2.69 3.66 3.21 1.95.46 2.34 1.15 2.34 1.87 0 .53-.39 1.39-2.1 1.39-1.6 0-2.23-.72-2.32-1.64H8.32c.1 1.7 1.36 2.66 2.86 2.97V19h2.34v-1.67c1.52-.29 2.72-1.16 2.72-2.82 0-1.47-1.09-2.49-3.93-3.16z" />
              </svg>
            </div>
            <span className={styles.amountText}>{giveBack.giveBackAmount}</span>
          </div>
        </div>

        {/* Footer */}
        <div className={styles.cardFooter}>
          {rulesElement}
          <div className={styles.slotsRow}>
            <span className={styles.slotsText}>
              {giveBack.remainingSlots} / {giveBack.giveBackTotalUsage} {t('slots_remaining_text')}
            </span>
          </div>

            {/* Claim action */}
            {!giveBack.hasClaimed && !passwordMode && (
              <button
                className={styles.claimButton}
                onClick={() => onClaim(giveBack)}
                disabled={claiming}
              >
                {claiming ? <span className={styles.claimSpinner} /> : t('claim_text')}
              </button>
            )}

            {!giveBack.hasClaimed && passwordMode && (
              <div className={styles.passwordSection}>
                <label className={styles.passwordLabel} htmlFor={`giveback-password-${giveBack.giveBackId}`}>
                  {t('password_text')}
                </label>
                <TextInput
                  id={`giveback-password-${giveBack.giveBackId}`}
                  value={passwordValue}
                  onChange={(v) => onPasswordChange(v)}
                  secureToggle
                  autoFocus
                  onKeyDown={(e) => { if (e.key === 'Enter') onPasswordSubmit(); }}
                  classNames={{
                    root: styles.textInputRoot,
                    field: styles.passwordInputWrapper,
                    input: applyTheme(styles, 'passwordInput'),
                    toggle: applyTheme(styles, 'eyeButton'),
                  }}
                />
                <div className={styles.passwordRow}>
                  <button
                    type="button"
                    className={styles.passwordCancelButton}
                    onClick={onPasswordCancel}
                    disabled={passwordSaving}
                  >
                    {t('cancel_text')}
                  </button>
                  <button
                    type="button"
                    className={styles.passwordSaveButton}
                    onClick={onPasswordSubmit}
                    disabled={!passwordValue || passwordSaving}
                  >
                    {passwordSaving ? <span className={styles.claimSpinner} /> : t('claim_text')}
                  </button>
                </div>
              </div>
            )}

          {/* Spent badge */}
          {giveBack.hasClaimed && giveBack.isSpent && (
            <div className={styles.spentBadge}>{t('spent_text')}</div>
          )}
        </div>
      </div>
    </div>
  );
};

// ── Page ─────────────────────────────────────────────────────────────────────

export default function GiveBackPage() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_give_back'));
  const { userData, __meta } = useUserData();
  const loaderRef = useInfiniteScrollObserver({ onLoadMore: () => callPaginate() });

  const [activeTab, setActiveTab] = useState<Tab>('unclaimed');
  const [paginateModel, setPaginateModel] = useState<PaginateModel>(new PaginateModel());
  const [fetchLoading, setFetchLoading] = useState(false);
  const [error, setError] = useState('');
  const [empty, setEmpty] = useState(false);

  // Claim state
  const [claimingId, setClaimingId] = useState<string | null>(null);
  const [pendingClaimId, setPendingClaimId] = useState<string | null>(null);
  const [showPasswordForId, setShowPasswordForId] = useState<string | null>(null);
  const [passwordValue, setPasswordValue] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const errorDialog = useDialog();

  const [giveBacks, demandGiveBacks, setGiveBacks] = useGiveBackModel(lang);
  const [isRefreshing, setIsRefreshing] = useState(false);

  // ── Derived lists ──────────────────────────────────────────────────────────
  const unclaimedList = giveBacks.filter(g => !g.hasClaimed);
  const claimedList = giveBacks.filter(g => g.hasClaimed);
  const activeList = activeTab === 'unclaimed' ? unclaimedList : claimedList;
  const isActiveListEmpty = activeList.length === 0;

  // ── Intersection observer for pagination ──────────────────────────────────

  // ── Fetch ──────────────────────────────────────────────────────────────────
  const fetchGiveBacks = useCallback(async (
    userData: UserData,
    limitBy: number,
    paginate: PaginateModel
  ): Promise<GiveBackModel[]> => {
    try {

      const { data, error } = await supabaseBrowser.rpc('get_give_back_code', {
        p_locale: lang,
        p_limit_by: limitBy,
        p_after_giveback: paginate.toJson(),
      });

      if (error) {
        console.error('[GiveBacks] error:', error);
        setError(t('error_occurred'));
        return [];
      }
      setError('');
      console.log('[GiveBacks] raw row sample:', data?.[0]);
      return (data || []).map((row: BackendGiveBackModel) => new GiveBackModel(row));
    } catch (err) {
      console.error('[GiveBacks] error:', err);
      setError(t('error_occurred'));
      return [];
    }
  }, [lang]);

  const extractLatest = (items: GiveBackModel[]) => {
    if (items.length > 0) {
      setPaginateModel(new PaginateModel({ sortId: items[items.length - 1].sortCreatedId }));
    }
  };

  const processGiveBacksPaginate = (newItems: GiveBackModel[]) => {
    const existingIds = giveBacks.map(g => g.giveBackId);
    const merged = [...giveBacks];
    for (const item of newItems) {
      if (!existingIds.includes(item.giveBackId)) merged.push(item);
    }
    setGiveBacks(merged);
  };

  useEffect(() => {
    if (!__meta.isHydrated || !userData || giveBacks.length > 0) return;

    demandGiveBacks(async ({ get, set }) => {
      setFetchLoading(true);
      const items = await fetchGiveBacks(userData, 10, new PaginateModel());
      extractLatest(items);
      set(items);
      setEmpty(items.length === 0);
      setFetchLoading(false);
    });
  }, [demandGiveBacks, userData, __meta.isHydrated, giveBacks.length]);

  const callPaginate = async () => {
    if (!userData || giveBacks.length <= 0) return;
    setFetchLoading(true);
    const items = await fetchGiveBacks(userData, 20, paginateModel);
    setFetchLoading(false);
    if (items.length > 0) {
      extractLatest(items);
      processGiveBacksPaginate(items);
    }
  };

  const refreshData = async () => {
    if (!userData || isRefreshing) return;
    setIsRefreshing(true);
    const items = await fetchGiveBacks(userData, 10, new PaginateModel());
    setIsRefreshing(false);
    setEmpty(items.length === 0);
    if (items.length > 0) {
      extractLatest(items);
      setGiveBacks(items);
    }
  };

  // ── Claim ──────────────────────────────────────────────────────────────────
  const executeClaim = async (giveBack: GiveBackModel, password?: string) => {
    if (!userData) return;
    setClaimingId(giveBack.giveBackId);
    try {
      const { data, error } = await supabaseBrowser.rpc('claim_giveback_code', {
        p_giveback_code: giveBack.giveBackCode,
        p_locale: lang,
        ...(password ? { p_password: password } : {}),
      });

      if (error) throw error;

      const status: string = data?.status ?? '';
      console.log('[GiveBacks] claim response:', { status, data, giveBackCode: giveBack.giveBackCode });

      if (status === 'Giveback.claimed') {
        const codeValue: string = data?.redeem_code_details?.redeem_code_value ?? giveBack.giveBackCode;
        setGiveBacks(prev =>
          prev.map(g =>
            g.giveBackId === giveBack.giveBackId
              ? GiveBackModel.from(g).copyWith({ hasClaimed: true, canClaim: false, redeemCodeValue: codeValue })
              : g
          )
        );
        setPendingClaimId(null);
        setShowPasswordForId(null);
        setPasswordValue('');
        setShowPassword(false);
        setActiveTab('claimed');
      } else if (status === 'Giveback.invalid_password') {
        console.warn('[GiveBacks] invalid password for:', giveBack.giveBackCode);
        setPasswordValue('');
        setShowPassword(false);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('invalid_password_text')}</p>
          </div>
        );
        setShowPasswordForId(null);
      } else if (status === 'Giveback.already_claimed') {
        console.warn('[GiveBacks] already claimed:', giveBack.giveBackCode);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('already_claimed_text')}</p>
          </div>
        );
      } else if (status === 'Giveback.exhausted') {
        console.warn('[GiveBacks] exhausted:', giveBack.giveBackCode);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('giveback_exhausted_text')}</p>
          </div>
        );
      } else if (status === 'Giveback.control_failed') {
        const msg = data?.error ?? t('error_occurred');
        console.warn('[GiveBacks] control failed:', msg);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{msg}</p>
          </div>
        );
      } else if (status === 'Giveback.not_found') {
        console.warn('[GiveBacks] not found — giveBackCode sent:', giveBack.giveBackCode);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('error_occurred')}</p>
          </div>
        );
      } else if (status === 'Giveback.code_generation_failed' || status === 'Giveback.failed') {
        console.error('[GiveBacks] server error:', status, data?.error);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('error_occurred')}</p>
          </div>
        );
      } else {
        console.error('[GiveBacks] unexpected status:', status, data);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('error_occurred')}</p>
          </div>
        );
      }
    } catch (err) {
      console.error('[GiveBacks] claim error:', err);
      errorDialog.open(
        <div style={{ textAlign: 'center' }}>
          <p>{t('error_occurred')}</p>
        </div>
      );
    } finally {
      setClaimingId(null);
    }
  };

  const handleClaim = (giveBack: GiveBackModel) => {
    // Always show confirmation dialog first
    errorDialog.open(
      <div style={{ textAlign: 'center' }}>
        <p>{t('confirm_claim_giveback', { code: giveBack.giveBackCode, amount: giveBack.giveBackAmount })}</p>
      </div>
    );
    setPendingClaimId(giveBack.giveBackId);
    setPasswordValue('');
    setShowPassword(false);
  };

  const handlePasswordCancel = () => {
    setShowPasswordForId(null);
    setPendingClaimId(null);
    setPasswordValue('');
    setShowPassword(false);
  };

  const handlePasswordSubmit = async () => {
    const pending = giveBacks.find((g) => g.giveBackId === showPasswordForId);
    if (!pending) return;
    await executeClaim(pending, passwordValue);
  };

  const confirmClaim = async () => {
    const pending = giveBacks.find((g) => g.giveBackId === pendingClaimId);
    if (!pending) return;
    errorDialog.close();
    
    // If has password, show password field
    if (pending.hasPassword) {
      setShowPasswordForId(pending.giveBackId);
      return;
    }
    
    // No password required, execute claim directly
    await executeClaim(pending);
    setPendingClaimId(null);

  };

  const togglePasswordVisibility = () => {
    setShowPassword((prev) => !prev);
  };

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
    onExit: () => { StateStack.core.clearScope('give_back_flow'); },
  });

  const goBack = async () => {
    await nav.pop();
  };

  // ── Search (SearchViewer): local filter of loaded give-backs + server get_give_back_code ──
  const [searchId, searchOps, isSearchOpen] = useSearchController();
  const [searchResults, setSearchResults] = useState<SearchResult<GiveBackModel>[]>([]);

  const queryGiveBacks = useCallback(
    async (cursor: PaginateModel | undefined, text: string): Promise<{ data: GiveBackModel[]; cursor?: PaginateModel }> => {
      if (!userData) return { data: [] };
      const after = cursor ?? new PaginateModel();
      const { data, error } = await supabaseBrowser.rpc('get_give_back_code', {
        p_locale: lang,
        p_limit_by: 20,
        p_after_giveback: after.toJson(),
        p_search_key: text || null,
      });
      if (error || !data) return { data: [] };
      const rows = (data as BackendGiveBackModel[]).map((row) => new GiveBackModel(row));
      const last = rows[rows.length - 1];
      return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
    },
    [userData, lang],
  );

  const searchIcon = (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <circle cx="11" cy="11" r="7" /><path d="M21 21l-4.3-4.3" />
    </svg>
  );

  // ── Render ─────────────────────────────────────────────────────────────────
  // Single mutually-exclusive view state (data > loading > error > empty).
  // Data is the active tab's list; `ready` waits for the fetch to resolve.
  const viewState = useViewState({
    hasData: activeList.length > 0,
    loading: giveBacks.length === 0 && fetchLoading,
    error: !!error,
    ready: giveBacks.length > 0 || empty || !!error,
  });

  return (
    <main className={`${applyTheme(styles, 'container')}`}>
      <header className={`${applyTheme(styles, 'header')}`}>
        <Header
          title={t('give_backs')}
          theme={theme}
          onBack={goBack}
          position="static"
          style={{ background: 'none', borderBottom: 'none', backdropFilter: 'none' }}
          actions={[
            {
              key: 'search',
              icon: searchIcon,
              onClick: searchOps.open,
              ariaLabel: t('search_text'),
            },
            {
              key: 'refresh',
              icon: (
                <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M21.5 2v6h-6M2.5 22v-6h6M2 11.5a10 10 0 0 1 18.8-4.3M22 12.5a10 10 0 0 1-18.8 4.2" />
                </svg>
              ),
              onClick: refreshData,
              loading: isRefreshing,
              ariaLabel: 'Refresh',
            },
          ]}
        />

        {/* Tabs */}
        <div className={`${applyTheme(styles, 'tabBar')}`}>
          <button
            className={`${styles.tab} ${activeTab === 'unclaimed' ? styles.tabActive : ''} ${applyTheme(styles, 'tab')}`}
            onClick={() => setActiveTab('unclaimed')}
          >
            {t('unclaimed_text')} {unclaimedList.length > 0 && <span className={styles.tabBadge}>{unclaimedList.length}</span>}
          </button>
          <button
            className={`${styles.tab} ${activeTab === 'claimed' ? styles.tabActive : ''} ${applyTheme(styles, 'tab')}`}
            onClick={() => setActiveTab('claimed')}
          >
            {t('claimed_text')} {claimedList.length > 0 && <span className={styles.tabBadge}>{claimedList.length}</span>}
          </button>
        </div>
      </header>

      <div className={styles.content}>
        {/* Exactly one status view at a time (data > loading > error > empty). */}
        {viewState === 'loading' && <LoadingView />}
        {viewState === 'error' && (
          <ErrorView text={error || t('error_occurred')} buttonText={t('try_again')} onButtonClick={refreshData} />
        )}
        {viewState === 'empty' && (
          <NoResultsView text={t('no_result_text')} buttonText={t('try_again')} onButtonClick={refreshData} />
        )}

        {activeList.map(giveBack => (
          <GiveBackCard
            key={giveBack.giveBackId}
            giveBack={giveBack}
            onClaim={handleClaim}
            claiming={claimingId === giveBack.giveBackId}
            passwordMode={showPasswordForId === giveBack.giveBackId}
            passwordValue={showPasswordForId === giveBack.giveBackId ? passwordValue : ''}
            onPasswordChange={setPasswordValue}
            onPasswordCancel={handlePasswordCancel}
            onPasswordSubmit={handlePasswordSubmit}
            showPassword={showPassword}
            onTogglePasswordVisibility={togglePasswordVisibility}
            passwordSaving={claimingId === giveBack.giveBackId}
          />
        ))}

        {activeList.length > 0 && <div ref={loaderRef} className={styles.loadMoreSentinel} />}
      </div>

      <errorDialog.DialogViewer
        historyRoute="giveback-error"
        title={pendingClaimId ? t('claim_text') : t('error_text')}
        buttons={[
          pendingClaimId
            ? { text: t('yes_text'), variant: 'primary', onClick: confirmClaim }
            : { text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() },
          pendingClaimId
            ? { text: t('no_text'), variant: 'secondary', onClick: () => { errorDialog.close(); setPendingClaimId(null); } }
            : undefined
        ].filter(Boolean) as any}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{
          backgroundColor: theme === 'light' ? '#fff' : '#121212',
          margin: '16px 16px',
          titleColor: theme === 'light' ? '#1a1a1a' : '#fff',
        }}
      />

      <SearchViewer<GiveBackModel, PaginateModel>
        historyRoute="search:giveback"
        id={searchId}
        isOpen={isSearchOpen}
        onClose={searchOps.close}
        debounceMs={350}
        minQueryLength={1}
        onInitialData={(text) => {
          if (!text) return giveBacks;
          const q = text.toLowerCase();
          return giveBacks.filter((g) => (g.giveBackCode || '').toLowerCase().includes(q));
        }}
        localDataDeps={[giveBacks]}
        queryData={queryGiveBacks}
        onRemoveDuplicateBy={(g) => g.giveBackId}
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
        {searchResults.map((r) => {
          const giveBack = r.data;
          return (
            <GiveBackCard
              key={giveBack.giveBackId}
              giveBack={giveBack}
              onClaim={handleClaim}
              claiming={claimingId === giveBack.giveBackId}
              passwordMode={showPasswordForId === giveBack.giveBackId}
              passwordValue={showPasswordForId === giveBack.giveBackId ? passwordValue : ''}
              onPasswordChange={setPasswordValue}
              onPasswordCancel={handlePasswordCancel}
              onPasswordSubmit={handlePasswordSubmit}
              showPassword={showPassword}
              onTogglePasswordVisibility={togglePasswordVisibility}
              passwordSaving={claimingId === giveBack.giveBackId}
            />
          );
        })}
      </SearchViewer>

    </main>
  );
}
