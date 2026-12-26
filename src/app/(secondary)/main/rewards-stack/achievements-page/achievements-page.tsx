'use client';

import { useEffect, useState, useRef, useCallback, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './achievements-page.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav, useInfiniteScrollObserver } from '@academix-admin/navigation-stack';
import { capitalize } from '@/utils/textUtils';

import TabMilestone from "@/models/tab-milestone";
import { useDemandState } from '@academix-admin/state-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import { BackendAchievementsModel } from '@/models/achievements-model';
import { AchievementsModel } from '@/models/achievements-model';
import { RewardClaimModel } from '@/models/achievements-model';
import { AchievementsProgressDetails } from '@/models/achievements-model';
import { PaginateModel } from '@/models/paginate-model';

import PageLoading from '@/components/Skeleton/PageLoading';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useAchievementsData } from '@/lib/stacks/milestone-stack';
import { useAchievementsModel } from '@/lib/stacks/achievements-stack';
import { AchievementsData } from '@/models/achievements-model';
import { StateStack } from '@academix-admin/state-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { Header } from '@academix-admin/header';
import { TrophyIcon } from '@/components/Icons/Icons';

import { dialogLayout } from '@/styles/dialog-layout';
import MilestoneCard from '../shared/milestone-card';
import { rewardClaimed } from '@/lib/stacks/effects';
interface AchievementsContainerProps {
  tab: string;
  achievementsModel: AchievementsModel[];
  setAchievementsModel: (models: AchievementsModel[]) => void;
  isLoading: boolean;
  error: string;
  handleCollected: () => void;
  onLoadMore: () => void;
  onRefresh: () => void;
}


const AchievementsCard: React.FC<{ achievements: AchievementsModel, tab: string, handleCollected: () => void }> = ({ achievements, tab, handleCollected }) => {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const errorDialog = useDialog();
  const { showToast, ToastComponent } = useTopViewer();
  const [collecting, setCollecting] = useState(false);
  const [achievementsModel, demandAchievementsModel, setAchievementsModel] = useAchievementsModel(lang, tab);
  const [collectAchievementsModel, demandCollectAchievementsModel, setCollectAchievementsModel] = useAchievementsModel(lang, 'AchievementTab.completed');
  const [achievementsData, demandAchievementsData, setAchievementsData] = useAchievementsData(lang);

  const progressCount = achievements.achievementsProgressDetails.achievementsProgressCount ?? 0;
  const progressRequired = achievements.achievementsProgressDetails.achievementsProgressRequired ?? 1;
  const progressPercentage = Math.min(100, Math.round((progressCount / Math.max(1, progressRequired)) * 100));
  const rewarded = achievements.achievementsProgressDetails.achievementsProgressRewarded === true;
  const redeem = achievements.achievementsProgressDetails.rewardRedeemCodeModel;
  const redeemCode = redeem?.value ?? null;
  const expires = redeem?.expires ?? null;

  const rewardText = useMemo(() => {
    try {
      // Format number
      return new Intl.NumberFormat(lang || undefined, { maximumFractionDigits: 2 }).format(
        achievements.rewardDetails?.rewardValue ?? 0
      );
    } catch {
      return String(achievements.rewardDetails?.rewardValue ?? 0);
    }
  }, [achievements.rewardDetails, lang]);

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


      const { data, error } = await supabaseBrowser.rpc("claim_user_achievements", {
        p_locale: lang,
        p_achievements_id: achievements.achievementsId
      });

      if (error) {
        console.error("Failed to claim achievements:", error);
        setCollecting(false);
        errorDialog.open(<p>{t('error_occurred')}</p>);
        return;
      }

      // _treasury_04: the reward's pot is empty; the claim stays open
      if (data.status === 'AchievementReward.pot_empty') {
        errorDialog.open(<p>{t('rw_refilling')}</p>);
        return;
      }

      if (data.status === 'AchievementReward.success') {
        const claimDetails = new RewardClaimModel(data.reward_claim_details);
        rewardClaimed();

        // 1. Find the achievements in achievementsModel
        const achievementsIndex = achievementsModel.findIndex(item => {
          const achievementsInstance = AchievementsModel.from(item);
          return achievementsInstance.achievementsId === achievements.achievementsId;
        });

        if (achievementsIndex === -1) {
          console.error("Achievements not found in achievementsModel");
          setCollecting(false);
          return;
        }

        // 2. Remove it from achievementsModel and create updated version
        const updatedAchievementsModel = [...achievementsModel];
        const achievementsToUpdate = updatedAchievementsModel.splice(achievementsIndex, 1)[0];

        // 3. Update the achievements with rewarded status
        const achievementsInstance = AchievementsModel.from(achievementsToUpdate);
        const updatedAchievements = achievementsInstance.copyWith({
          achievementsProgressDetails: achievementsInstance.achievementsProgressDetails.copyWithRewarded(
            true,
            claimDetails.redeemCode
          )
        });

        // 4. Add the updated achievements to collectAchievementsModel
        setCollectAchievementsModel([updatedAchievements, ...collectAchievementsModel]);

        setAchievementsModel(updatedAchievementsModel);

        // Update achievements count data
        if (data.achievements_count_details) {
          const achievementsCount = new AchievementsData(data.achievements_count_details);
          setAchievementsData(achievementsCount);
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
        historyRoute="achievements-error"
        title={t('error_text')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
      <MilestoneCard
        id={achievements.achievementsId}
        title={achievements.achievementsTitle}
        description={achievements.achievementsDescription}
        image={achievements.achievementsImage}
        icon={<TrophyIcon />}
        rewardText={rewardText}
        progressCount={progressCount}
        progressRequired={progressRequired}
        rewarded={rewarded}
        redeemCode={redeemCode}
        isExpired={isExpired}
        expiryText={expiryText}
        instruction={achievements.rewardDetails?.rewardInstruction ?? null}
        collecting={collecting}
        onCollect={handleCollect}
        onCopy={(code) => handleCopy(code)}
      />
    </>
  );
}


const AchievementsContainer: React.FC<AchievementsContainerProps> = ({
  tab,
  achievementsModel,
  setAchievementsModel,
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
  const viewState = achievementsModel.length > 0
    ? 'data'
    : isLoading
      ? 'loading'
      : error
        ? 'error'
        : 'empty';

  return (
    <div className={styles.achievementsList}>
      {achievementsModel.map((achievements) => (
        <AchievementsCard key={achievements.achievementsId} achievements={achievements} tab={tab} handleCollected={handleCollected} />
      ))}

      {viewState === 'data' && achievementsModel.length > 10 && <div ref={loaderRef} className={styles.loadMoreSentinel}></div>}
      {viewState === 'loading' && <PageLoading onRetry={onRefresh} />}
      {viewState === 'error' && (<ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={onRefresh} />)}
      {viewState === 'empty' && (<NoResultsView text={t('no_result_text')} buttonText={t('try_again')} onButtonClick={onRefresh} />)}
    </div>
  );
};

export default function AchievementsPage() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_achievements'));
  const { userData } = useUserData();

  const [activeTabs, setActiveTabs] = useState<TabMilestone[]>([
    { id: 'AchievementTab.all', label: t('all_text'), active: true },
    { id: 'AchievementTab.active', label: t('active_text'), active: false },
    { id: 'AchievementTab.pending', label: t('pending_text'), active: false },
    { id: 'AchievementTab.completed', label: t('completed_text'), active: false }
  ]);

  const [tabCounts, setTabCounts] = useState<Record<string, number>>({
    'AchievementTab.all': 0,
    'AchievementTab.active': 0,
    'AchievementTab.pending': 0,
    'AchievementTab.completed': 0
  });

  const [achievementsData, demandAchievementsData] = useAchievementsData(lang);

  // Store data for all tabs
  const [allModel, , setAllModel] = useAchievementsModel(lang, 'AchievementTab.all');
  const [activeModel, , setActiveModel] = useAchievementsModel(lang, 'AchievementTab.active');
  const [pendingModel, , setPendingModel] = useAchievementsModel(lang, 'AchievementTab.pending');
  const [completedModel, , setCompletedModel] = useAchievementsModel(lang, 'AchievementTab.completed');

  // tab → model / setter maps (so 'all' and the status tabs are handled uniformly, no ternary sprawl)
  const modelsByTab: Record<string, AchievementsModel[]> = {
    'AchievementTab.all': allModel,
    'AchievementTab.active': activeModel,
    'AchievementTab.pending': pendingModel,
    'AchievementTab.completed': completedModel,
  };
  const setModelsByTab: Record<string, (m: AchievementsModel[]) => void> = {
    'AchievementTab.all': setAllModel,
    'AchievementTab.active': setActiveModel,
    'AchievementTab.pending': setPendingModel,
    'AchievementTab.completed': setCompletedModel,
  };

  const [paginateModels, setPaginateModels] = useState<Record<string, PaginateModel>>({
    'AchievementTab.all': new PaginateModel(),
    'AchievementTab.active': new PaginateModel(),
    'AchievementTab.pending': new PaginateModel(),
    'AchievementTab.completed': new PaginateModel()
  });

  const [loadingStates, setLoadingStates] = useState<Record<string, boolean>>({
    'AchievementTab.all': false,
    'AchievementTab.active': false,
    'AchievementTab.pending': false,
    'AchievementTab.completed': false
  });

  const [errorStates, setErrorStates] = useState<Record<string, string>>({
    'AchievementTab.all': '',
    'AchievementTab.active': '',
    'AchievementTab.pending': '',
    'AchievementTab.completed': ''
  });

  // Fetch function for a specific tab
  const fetchTabData = useCallback(async (tabId: string, limitBy: number, paginate: PaginateModel) => {
    if (!userData) return [];

    try {


      const { data, error } = await supabaseBrowser.rpc("fetch_user_achievements", {
        p_locale: lang,
        p_limit_by: limitBy,
        p_achievement_tab: tabId,
        p_after_achievements: paginate.toJson(),
      });

      if (error) {
        console.error(`[AchievementsPage] Error fetching ${tabId}:`, error);
        setErrorStates(prev => ({ ...prev, [tabId]: t('error_fetching_achievements') }));
        return [];
      }

      setErrorStates(prev => ({ ...prev, [tabId]: '' }));
      return (data || []).map((row: BackendAchievementsModel) => new AchievementsModel(row));
    } catch (err) {
      console.error(`[AchievementsPage] Error fetching ${tabId}:`, err);
      setErrorStates(prev => ({ ...prev, [tabId]: t('error_fetching_achievements') }));
      return [];
    }
  }, [userData, lang, t]);

  // Fetch all tabs in parallel on mount
  useEffect(() => {
    if (!userData) return;

    const fetchAllTabs = async () => {
      // Show ALL first (the default tab the user lands on), THEN load the status tabs in the background.
      setLoadingStates(prev => ({ ...prev, 'AchievementTab.all': true }));
      const allModels = await fetchTabData('AchievementTab.all', 10, new PaginateModel());
      if (allModels.length > 0) {
        const last = allModels[allModels.length - 1];
        setPaginateModels(prev => ({ ...prev, 'AchievementTab.all': new PaginateModel({ sortId: last.sortCreatedId }) }));
      }
      setAllModel(allModels);
      setLoadingStates(prev => ({ ...prev, 'AchievementTab.all': false }));

      const tabs = ['AchievementTab.active', 'AchievementTab.pending', 'AchievementTab.completed'];

      setLoadingStates(prev => ({ ...prev, 'AchievementTab.active': true, 'AchievementTab.pending': true, 'AchievementTab.completed': true }));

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
        if (tab === 'AchievementTab.active') setActiveModel(models);
        else if (tab === 'AchievementTab.pending') setPendingModel(models);
        else if (tab === 'AchievementTab.completed') setCompletedModel(models);
      });

      setLoadingStates(prev => ({ ...prev, 'AchievementTab.active': false, 'AchievementTab.pending': false, 'AchievementTab.completed': false }));
    };

    fetchAllTabs();
  }, [userData, fetchTabData, setAllModel, setActiveModel, setPendingModel, setCompletedModel]);

  // Update counts from models (only when models actually change)
  useEffect(() => {
    const newCounts = {
      'AchievementTab.all': allModel.length,
      'AchievementTab.active': activeModel.length,
      'AchievementTab.pending': pendingModel.length,
      'AchievementTab.completed': completedModel.length
    };

    // Only update if counts actually changed
    if (JSON.stringify(newCounts) !== JSON.stringify(tabCounts)) {
      setTabCounts(newCounts);
    }
  }, [allModel.length, activeModel.length, pendingModel.length, completedModel.length]);

  // Update counts when achievementsData changes
  useEffect(() => {
    if (achievementsData) {
      setTabCounts({
        'AchievementTab.all': achievementsData.achievementsCount,
        'AchievementTab.active': achievementsData.achievementsCount - achievementsData.achievementsFinished,
        'AchievementTab.pending': achievementsData.achievementsNotRewarded,
        'AchievementTab.completed': achievementsData.achievementsCompleted
      });
    }
  }, [achievementsData]);

  // Load more for current tab
  const handleLoadMore = useCallback(async () => {
    const currentTab = activeTabs.find((tab: TabMilestone) => tab.active)?.id;
    if (!currentTab || loadingStates[currentTab]) return;

    setLoadingStates(prev => ({ ...prev, [currentTab]: true }));

    const byTab: Record<string, AchievementsModel[]> = {
      'AchievementTab.all': allModel, 'AchievementTab.active': activeModel,
      'AchievementTab.pending': pendingModel, 'AchievementTab.completed': completedModel,
    };
    const setByTab: Record<string, (m: AchievementsModel[]) => void> = {
      'AchievementTab.all': setAllModel, 'AchievementTab.active': setActiveModel,
      'AchievementTab.pending': setPendingModel, 'AchievementTab.completed': setCompletedModel,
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

      const oldIds = currentModel.map((e: AchievementsModel) => e.achievementsId);
      const merged = [...currentModel, ...newModels.filter((m: AchievementsModel) => !oldIds.includes(m.achievementsId))];

      setByTab[currentTab]?.(merged);
    }

    setLoadingStates(prev => ({ ...prev, [currentTab]: false }));
  }, [activeTabs, allModel, activeModel, pendingModel, completedModel, loadingStates, paginateModels, fetchTabData, setAllModel, setActiveModel, setPendingModel, setCompletedModel]);

  // Get active tab
  const activeTab = activeTabs.find(tab => tab.active)?.id || 'AchievementTab.all';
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
    setActiveTab('AchievementTab.completed');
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

  const goBack = async () => {
    await nav.pop();
    StateStack.core.clearScope('achievements_flow');
  };

  return (
    <main className={`${applyTheme(styles, 'container')}`}>


      <Header title={t('achievements_text')} theme={theme} onBack={goBack} />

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

        <AchievementsContainer
          tab={activeTab}
          achievementsModel={currentModel}
          setAchievementsModel={currentSetModel}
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