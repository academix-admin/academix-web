'use client';


import styles from './rewards-stack.module.css';
import {useNav } from "@academix-admin/navigation-stack";
import NavigationStack from "@academix-admin/navigation-stack";
import RewardsPage from "./rewards-page/rewards-page";
import MissionPage from "./mission-page/mission-page";
import AchievementsPage from "./achievements-page/achievements-page";
import RewardsInfo from "../shared/rewards-info/rewards-info";
import WatchEarn from "./earn/watch-earn";
import HuntsPage from "./earn/hunts-page";
import { SHARED_PAGES } from '../shared/shared-pages';


const rewardsStackNavLink = {
  reward_page: RewardsPage,
  mission_page: MissionPage,
  achievements_page: AchievementsPage,
  rewards_info: RewardsInfo,
  watch_earn: WatchEarn,
  hunts_page: HuntsPage,
};

export const RewardsStack = () => (
  <NavigationStack
    additionalNavLinks={[SHARED_PAGES]}
    id="rewards-stack"
    navLink={rewardsStackNavLink}
    entry="reward_page"
    syncHistory
    transition="slide"
    persist
  />
);


