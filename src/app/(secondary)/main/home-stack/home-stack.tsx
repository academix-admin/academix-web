'use client';

import styles from './home-stack.module.css';
import {useNav } from "@academix-admin/navigation-stack";
import NavigationStack from "@academix-admin/navigation-stack";
import HomePage from "./home-page/home-page";
import NotificationPage from "./notification-page/notification-page";
import QuizResultPage from "../shared/quiz-result-page/quiz-result-page";
import ShareMaker from "./share-maker/share-maker";
import ShareGroups from "./share-groups/share-groups";
import ShareGroupPage from "./share-groups/share-group";
import SharePreview from "./share-preview/share-preview";
import { SHARED_PAGES } from '../shared/shared-pages';


const homeStackNavLink = {
  home_page: HomePage,
  notification_page: NotificationPage,
  quiz_result_page: QuizResultPage,
  share_maker: ShareMaker,
  share_groups: ShareGroups,
  share_group: ShareGroupPage,
  share_preview: SharePreview
};

export const HomeStack = () => (
  <NavigationStack
    additionalNavLinks={[SHARED_PAGES]}
    id="home-stack"
    navLink={homeStackNavLink}
    entry="home_page"
    syncHistory
    transition="slide"
    persist
  />
);


