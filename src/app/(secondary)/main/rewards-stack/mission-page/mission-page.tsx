'use client';

import { useEffect, useState, useRef, useCallback, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './mission-page.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav, useInfiniteScrollObserver, usePageLifecycle } from "@academix-admin/navigation-stack";
import { capitalize } from '@/utils/textUtils';

import TabMilestone from "@/models/tab-milestone";
import { useDemandState } from '@academix-admin/state-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import { BackendMissionModel } from '@/models/mission-model';
import { MissionModel } from '@/models/mission-model';
import { RewardClaimModel } from '@/models/mission-model';
import { MissionProgressDetails } from '@/models/mission-model';
import { PaginateModel } from '@/models/paginate-model';

import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useMissionData } from '@/lib/stacks/milestone-stack';
import { useMissionModel } from '@/lib/stacks/mission-stack';
import { MissionData } from '@/models/mission-model';
import { StateStack } from '@academix-admin/state-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { Header } from '@academix-admin/header';
import { FlagIcon } from '@/components/Icons/Icons';

interface MissionContainerProps {
  tab: string;
  missionModel: MissionModel[];
  setMissionModel: (models: MissionModel[]) => void;
  isLoading: boolean;
  error: string;
  handleCollected: () => void;
  onLoadMore: () => void;
  onRefresh: () => void;
}


const MissionCard: React.FC<{ mission: MissionModel, tab: string, handleCollected: () => void }> = ({ mission, tab, handleCollected }) => {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const errorDialog = useDialog();
  const { showToast, ToastComponent } = useTopViewer();
  const [collecting, setCollecting] = useState(false);
  const [missionModel, demandMissionModel, setMissionModel] = useMissionModel(lang, tab);
  const [collectMissionModel, demandCollectMissionModel, setCollectMissionModel] = useMissionModel(lang, 'MissionTab.completed');
  const [missionData, demandMissionData, setMissionData] = useMissionData(lang);

  const progressCount = mission.missionProgressDetails.missionProgressCount ?? 0;
  const progressRequired = mission.missionProgressDetails.missionProgressRequired ?? 1;
  const progressPercentage = Math.min(100, Math.round((progressCount / Math.max(1, progressRequired)) * 100));
  const rewarded = mission.missionProgressDetails.missionProgressRewarded === true;
  const redeem = mission.missionProgressDetails.rewardRedeemCodeModel;
  const redeemCode = redeem?.value ?? null;
  const expires = redeem?.expires ?? null;

  const rewardText = useMemo(() => {
    try {
      // Format number
      return new Intl.NumberFormat(lang || undefined, { maximumFractionDigits: 2 }).format(
        mission.rewardDetails?.rewardValue ?? 0
      );
    } catch {
      return String(mission.rewardDetails?.rewardValue ?? 0);
    }
  }, [mission.rewardDetails, lang]);

  const handleCopy = async (text?: string) => {
    if (!text) return;
    try {
      await copyToClipboard(text);
      showToast(t('code_copied') || 'Code copied to clipboard', 'success');
    } catch (err) {
      console.error('Failed to copy:', err);
      showToast(t('copy_failed') || 'Failed to copy code', 'error');
    }
  };

  const handleCollect = async () => {
    if (!userData) {
      console.warn("User data not available");
      return;
    }

    try {
      setCollecting(true);


      const { data, error } = await supabaseBrowser.rpc("claim_user_mission", {
        p_locale: lang,
        p_mission_id: mission.missionId
      });

      if (error) {
        console.error("Failed to claim mission:", error);
        setCollecting(false);
        errorDialog.open(<p>{t('error_occurred')}</p>);
        return;
      }

      if (data.status === 'MissionReward.success') {
        const claimDetails = new RewardClaimModel(data.reward_claim_details);

        // 1. Find the mission in missionModel
        const missionIndex = missionModel.findIndex(item => {
          const missionInstance = MissionModel.from(item);
          return missionInstance.missionId === mission.missionId;
        });

        if (missionIndex === -1) {
          console.error("Mission not found in missionModel");
          setCollecting(false);
          return;
        }

        // 2. Remove it from missionModel and create updated version
        const updatedMissionModel = [...missionModel];
        const missionToUpdate = updatedMissionModel.splice(missionIndex, 1)[0];

        // 3. Update the mission with rewarded status
        const missionInstance = MissionModel.from(missionToUpdate);
        const updatedMission = missionInstance.copyWith({
          missionProgressDetails: missionInstance.missionProgressDetails.copyWithRewarded(
            true,
            claimDetails.redeemCode
          )
        });

        // 4. Add the updated mission to collectMissionModel
        setCollectMissionModel([updatedMission, ...collectMissionModel]);

        setMissionModel(updatedMissionModel);

        // Update mission count data
        if (data.mission_count_details) {
          const missionCount = new MissionData(data.mission_count_details);
          setMissionData(missionCount);
          handleCollected();
        }
      }
    } catch (err) {
      console.error("Unexpected error in handleCollect:", err);
      errorDialog.open(<p>{t('error_occurred')}</p>);
    } finally {
      setCollecting(false);
    }
  };

  const formattedExpiry = expires ? new Date(expires) : null;
  const isExpired = formattedExpiry ? formattedExpiry < new Date() : false;
  const expiryText = formattedExpiry && !isExpired
    ? formattedExpiry.toLocaleString(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: 'numeric' })
    : null;

  return (
    <>
      <ToastComponent />
      <errorDialog.DialogViewer
        historyRoute="mission-error"
        title={t('error_text')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ backgroundColor: theme === 'light' ? '#fff' : '#121212', margin: '16px 16px', titleColor: theme === 'light' ? '#1a1a1a' : '#fff' }}
      />
      <div className={styles.missionCard} role="group" aria-labelledby={`mission-${mission.missionId}`}>
        {/* TOP SECTION (lighter/green) */}
        <div className={styles.missionCardTop}>
          <div className={styles.missionHeader}>
            <div className={styles.missionIcon}>
              {mission.missionImage ? (
                <Image src={mission.missionImage} alt={mission.missionTitle} width={56} height={56} className={styles.iconImg} />
              ) : (
                <div className={styles.placeholderIcon}><FlagIcon /></div>
              )}
            </div>

            <div className={styles.missionInfo}>
              <h3 id={`mission-${mission.missionId}`} className={styles.missionTitle}>
                {mission.missionTitle}
              </h3>
              <p className={styles.missionDescription}>
                {mission.missionDescription}
              </p>


              <div className={styles.pointsWrap}>
                <div className={styles.pointsRow}>
                  <svg viewBox="0 0 24 24" width="20" height="20" className={styles.coinSvg} aria-hidden>
                    <circle cx="12" cy="12" r="10" fill="white" stroke="none" />
                  </svg>
                  <span className={styles.pointsText}>{rewardText}</span>
                </div>

                <div className={styles.progressCount}>
                  {progressCount}/{progressRequired}
                </div>
              </div>

            </div>
          </div>
        </div>

        {/* BOTTOM SECTION (darker) */}
        <div className={styles.missionCardBottom}>
          {/* If not yet rewarded: show Instructions heading (like Dart) */}
          {!rewarded && (
            <div className={styles.instructionsRow}>
              <div className={styles.instructionsTitle}>{t('instructions_text')}</div>
              <div className={styles.instructionsBody}>
                {mission.rewardDetails?.rewardInstruction ?? mission.rewardDetails.rewardInstruction ?? t('no_instructions') ?? ''}
              </div>
            </div>
          )}

          {/* Expiry row (shown when there is an expiry — in Dart they show it when rewardRedeemCodeModel?.expires != null) */}
          {(expiryText || isExpired) && (
            <div className={styles.expiresRow}>
              <div className={styles.expiresText}>
                {isExpired ? t('expired_text') : t('expires_text', { date: expiryText! })}
              </div>
              {/* small copy icon next to expiry (like screenshot shows) - clicking should not copy code */}
              {redeemCode && (
                <button
                  className={styles.smallIconButton}
                  title={'copy'}
                  onClick={(e) => {
                    handleCopy(redeemCode);
                  }}
                >
                  {/* simple square icon */}
                  <svg width="18" height="18" viewBox="0 0 24 24" fill="none" aria-hidden>
                    <rect x="9" y="9" width="9" height="9" stroke="currentColor" strokeWidth="1.6" rx="1" />
                    <rect x="4.5" y="4.5" width="9" height="9" stroke="currentColor" strokeWidth="1.2" rx="1" />
                  </svg>
                </button>
              )}
            </div>
          )}

          {/* If rewarded: show code (centered) OR fallback to rewarded text */}
          {rewarded ? (
            <div className={styles.redeemBlock}>
              {redeemCode ? (
                <>
                  <div className={styles.redeemCodeLarge}>{redeemCode}</div>
                </>
              ) : (
                <div className={styles.redeemedText}>
                  {t('rewarded_text')}
                </div>
              )}
            </div>
          ) : (
            // Not rewarded: show collect button if progress complete, otherwise nothing
            progressRequired === progressCount ? <div className={styles.actionRow}>
              <button
                className={styles.collectButton}
                onClick={handleCollect}
                disabled={collecting}
              >
                {collecting ? <span className={styles.moreSpinner}></span> : t('collect_text')}
              </button>
            </div> : <></>
          )}
        </div>
      </div>
    </>
  );
}


const MissionContainer: React.FC<MissionContainerProps> = ({
  tab,
  missionModel,
  setMissionModel,
  isLoading,
  error,
  handleCollected,
  onLoadMore,
  onRefresh
}) => {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();

  const loaderRef = useInfiniteScrollObserver({ onLoadMore: () => onLoadMore(), loading: isLoading });

  // Exactly one status view at a time (data > loading > error > empty).
  const viewState = missionModel.length > 0
    ? 'data'
    : isLoading
      ? 'loading'
      : error
        ? 'error'
        : 'empty';

  return (
    <div className={styles.missionsList}>
      {missionModel.map((mission) => (
        <MissionCard key={mission.missionId} mission={mission} tab={tab} handleCollected={handleCollected} />
      ))}

      {viewState === 'data' && missionModel.length > 10 && <div ref={loaderRef} className={styles.loadMoreSentinel}></div>}
      {viewState === 'loading' && <LoadingView />}
      {viewState === 'error' && (<ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={onRefresh} />)}
      {viewState === 'empty' && (<NoResultsView text={t('no_result_text')} buttonText={t('try_again')} onButtonClick={onRefresh} />)}
    </div>
  );
};

export default function MissionPage() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_mission'));
  const { userData } = useUserData();

  const [activeTabs, setActiveTabs] = useState<TabMilestone[]>([
    { id: 'MissionTab.all', label: t('all_text'), active: true },
    { id: 'MissionTab.active', label: t('active_text'), active: false },
    { id: 'MissionTab.pending', label: t('pending_text'), active: false },
    { id: 'MissionTab.completed', label: t('completed_text'), active: false }
  ]);

  const [tabCounts, setTabCounts] = useState<Record<string, number>>({
    'MissionTab.all': 0,
    'MissionTab.active': 0,
    'MissionTab.pending': 0,
    'MissionTab.completed': 0
  });

  const [missionData, demandMissionData] = useMissionData(lang);

  // Store data for all tabs
  const [allModel, , setAllModel] = useMissionModel(lang, 'MissionTab.all');
  const [activeModel, , setActiveModel] = useMissionModel(lang, 'MissionTab.active');
  const [pendingModel, , setPendingModel] = useMissionModel(lang, 'MissionTab.pending');
  const [completedModel, , setCompletedModel] = useMissionModel(lang, 'MissionTab.completed');

  // tab → model / setter maps (so 'all' and the status tabs are handled uniformly, no ternary sprawl)
  const modelsByTab: Record<string, MissionModel[]> = {
    'MissionTab.all': allModel,
    'MissionTab.active': activeModel,
    'MissionTab.pending': pendingModel,
    'MissionTab.completed': completedModel,
  };
  const setModelsByTab: Record<string, (m: MissionModel[]) => void> = {
    'MissionTab.all': setAllModel,
    'MissionTab.active': setActiveModel,
    'MissionTab.pending': setPendingModel,
    'MissionTab.completed': setCompletedModel,
  };

  const [paginateModels, setPaginateModels] = useState<Record<string, PaginateModel>>({
    'MissionTab.all': new PaginateModel(),
    'MissionTab.active': new PaginateModel(),
    'MissionTab.pending': new PaginateModel(),
    'MissionTab.completed': new PaginateModel()
  });

  const [loadingStates, setLoadingStates] = useState<Record<string, boolean>>({
    'MissionTab.all': false,
    'MissionTab.active': false,
    'MissionTab.pending': false,
    'MissionTab.completed': false
  });

  const [errorStates, setErrorStates] = useState<Record<string, string>>({
    'MissionTab.all': '',
    'MissionTab.active': '',
    'MissionTab.pending': '',
    'MissionTab.completed': ''
  });

  // Fetch function for a specific tab
  const fetchTabData = useCallback(async (tabId: string, limitBy: number, paginate: PaginateModel) => {
    if (!userData) return [];

    try {


      const { data, error } = await supabaseBrowser.rpc("fetch_user_missions", {
        p_locale: lang,
        p_limit_by: limitBy,
        p_mission_tab: tabId,
        p_after_missions: paginate.toJson(),
      });

      if (error) {
        console.error(`[MissionPage] Error fetching ${tabId}:`, error);
        setErrorStates(prev => ({ ...prev, [tabId]: t('error_fetching_missions') }));
        return [];
      }

      setErrorStates(prev => ({ ...prev, [tabId]: '' }));
      return (data || []).map((row: BackendMissionModel) => new MissionModel(row));
    } catch (err) {
      console.error(`[MissionPage] Error fetching ${tabId}:`, err);
      setErrorStates(prev => ({ ...prev, [tabId]: t('error_fetching_missions') }));
      return [];
    }
  }, [userData, lang, t]);

  // Fetch all tabs in parallel on mount
  useEffect(() => {
    if (!userData) return;

    const fetchAllTabs = async () => {
      // Show ALL first (the default tab the user lands on), THEN load the status tabs in the background.
      setLoadingStates(prev => ({ ...prev, 'MissionTab.all': true }));
      const allModels = await fetchTabData('MissionTab.all', 10, new PaginateModel());
      if (allModels.length > 0) {
        const last = allModels[allModels.length - 1];
        setPaginateModels(prev => ({ ...prev, 'MissionTab.all': new PaginateModel({ sortId: last.sortCreatedId }) }));
      }
      setAllModel(allModels);
      setLoadingStates(prev => ({ ...prev, 'MissionTab.all': false }));

      const tabs = ['MissionTab.active', 'MissionTab.pending', 'MissionTab.completed'];

      setLoadingStates(prev => ({ ...prev, 'MissionTab.active': true, 'MissionTab.pending': true, 'MissionTab.completed': true }));

      const results = await Promise.all(
        tabs.map(async (tabId) => {
          const models = await fetchTabData(tabId, 10, new PaginateModel());
          return { tab: tabId, models };
        })
      );

      results.forEach(({ tab, models }) => {
        if (models.length > 0) {
          const lastItem = models[models.length - 1];
          setPaginateModels(prev => ({
            ...prev,
            [tab]: new PaginateModel({ sortId: lastItem.sortCreatedId })
          }));
        }

        // Directly set the models without triggering hook demand
        if (tab === 'MissionTab.active') setActiveModel(models);
        else if (tab === 'MissionTab.pending') setPendingModel(models);
        else if (tab === 'MissionTab.completed') setCompletedModel(models);
      });

      setLoadingStates(prev => ({ ...prev, 'MissionTab.active': false, 'MissionTab.pending': false, 'MissionTab.completed': false }));
    };

    fetchAllTabs();
  }, [userData, fetchTabData, setAllModel, setActiveModel, setPendingModel, setCompletedModel]);

  // Update counts from models (only when models actually change)
  useEffect(() => {
    const newCounts = {
      'MissionTab.all': allModel.length,
      'MissionTab.active': activeModel.length,
      'MissionTab.pending': pendingModel.length,
      'MissionTab.completed': completedModel.length
    };

    // Only update if counts actually changed
    if (JSON.stringify(newCounts) !== JSON.stringify(tabCounts)) {
      setTabCounts(newCounts);
    }
  }, [allModel.length, activeModel.length, pendingModel.length, completedModel.length]);

  // Update counts when missionData changes
  useEffect(() => {
    if (missionData) {
      setTabCounts({
        'MissionTab.all': missionData.missionCount,
        'MissionTab.active': missionData.missionCount - missionData.missionFinished,
        'MissionTab.pending': missionData.missionNotRewarded,
        'MissionTab.completed': missionData.missionCompleted
      });
    }
  }, [missionData]);

  // Load more for current tab
  const handleLoadMore = useCallback(async () => {
    const currentTab = activeTabs.find(tab => tab.active)?.id;
    if (!currentTab || loadingStates[currentTab]) return;

    setLoadingStates(prev => ({ ...prev, [currentTab]: true }));

    const byTab: Record<string, MissionModel[]> = {
      'MissionTab.all': allModel, 'MissionTab.active': activeModel,
      'MissionTab.pending': pendingModel, 'MissionTab.completed': completedModel,
    };
    const setByTab: Record<string, (m: MissionModel[]) => void> = {
      'MissionTab.all': setAllModel, 'MissionTab.active': setActiveModel,
      'MissionTab.pending': setPendingModel, 'MissionTab.completed': setCompletedModel,
    };
    const currentModel = byTab[currentTab] ?? [];

    if (currentModel.length === 0) {
      setLoadingStates(prev => ({ ...prev, [currentTab]: false }));
      return;
    }

    const newModels = await fetchTabData(currentTab, 20, paginateModels[currentTab]);

    if (newModels.length > 0) {
      const lastItem = newModels[newModels.length - 1];
      setPaginateModels(prev => ({
        ...prev,
        [currentTab]: new PaginateModel({ sortId: lastItem.sortCreatedId })
      }));

      const oldIds = currentModel.map((e: MissionModel) => e.missionId);
      const merged = [...currentModel, ...newModels.filter((m: MissionModel) => !oldIds.includes(m.missionId))];

      setByTab[currentTab]?.(merged);
    }

    setLoadingStates(prev => ({ ...prev, [currentTab]: false }));
  }, [activeTabs, allModel, activeModel, pendingModel, completedModel, loadingStates, paginateModels, fetchTabData, setAllModel, setActiveModel, setPendingModel, setCompletedModel]);

  // Get active tab
  const activeTab = activeTabs.find(tab => tab.active)?.id || 'MissionTab.all';
  const currentModel = modelsByTab[activeTab] ?? [];
  const currentSetModel = setModelsByTab[activeTab] ?? setAllModel;

  // Set active tab
  const setActiveTab = (id: string) => {
    setActiveTabs(prev => prev.map(tab => ({
      ...tab,
      active: tab.id === id
    })));
  };


  const handleCollected = () => {
    setActiveTab('MissionTab.completed');
  };

  // Re-fetch the active tab from scratch (drives the empty/error "Try Again" button).
  const handleRefresh = useCallback(async () => {
    const tab = activeTab;
    if (loadingStates[tab]) return;
    setLoadingStates(prev => ({ ...prev, [tab]: true }));
    const models = await fetchTabData(tab, 10, new PaginateModel());
    if (models.length > 0) {
      const last = models[models.length - 1];
      setPaginateModels(prev => ({ ...prev, [tab]: new PaginateModel({ sortId: last.sortCreatedId }) }));
    }
    (setModelsByTab[tab] ?? setAllModel)(models);
    setLoadingStates(prev => ({ ...prev, [tab]: false }));
  }, [activeTab, loadingStates, fetchTabData, setAllModel, setActiveModel, setPendingModel, setCompletedModel]);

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
    onExit: () => { StateStack.core.clearScope('mission_flow'); },
  });

  const goBack = async () => {
    await nav.pop();
  };

  return (
    <main className={`${applyTheme(styles, 'container')}`}>


      <Header title={t('missions_text')} theme={theme} onBack={goBack} />

      <div className={styles.innerBody}>
        <div className={styles.tab_switcher}>
          {activeTabs.map((tab) => (
            <button
              key={tab.id}
              className={`${styles.tab} ${tab.active ? styles.tab_active : ''} ${applyTheme(styles, 'tab')}`}
              onClick={() => setActiveTab(tab.id)}
            >
              {capitalize(tab.label)}
              {tabCounts[tab.id] > 0 && (
                <span className={styles.tabCount}> ({tabCounts[tab.id]})</span>
              )}
            </button>
          ))}
        </div>

        <MissionContainer
          tab={activeTab}
          missionModel={currentModel}
          setMissionModel={currentSetModel}
          isLoading={loadingStates[activeTab]}
          error={errorStates[activeTab]}
          handleCollected={handleCollected}
          onLoadMore={handleLoadMore}
          onRefresh={handleRefresh}
        />
      </div>
    </main>
  );
}