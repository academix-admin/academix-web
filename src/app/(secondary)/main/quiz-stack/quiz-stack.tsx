'use client';

import styles from './quiz-stack.module.css';
import {useNav } from "@academix-admin/navigation-stack";
import NavigationStack from "@academix-admin/navigation-stack";
import QuizPage from "./quiz-page/quiz-page";
import QuizChallenge from "./quiz-challenge/quiz-challenge";
import HostPage from "./host-page/host-page";
import QuizCommitment from "./quiz-commitment/quiz-commitment";
import PoolMembers from "./pool-members/pool-members";
import Pin from "../shared/pin/pin";
import ContributionDashboardPage from "./contribution-dashboard-page/contribution-dashboard-page";
import CreatorLibrary from "./creator-library/creator-library";
import CreatorTopics from "./creator-topics/creator-topics";
import CreatorQuestions from "./creator-questions/creator-questions";
import CreatorAddQuestion from "./creator-add-question/creator-add-question";
import CreatorAddTopic from "./creator-add-topic/creator-add-topic";
import CreatorQuestionNote from "./creator-question-note/creator-question-note";
import TranslatePage from './translate/translate-page';
import CheckTranslations from './translate/check-translations';
import { SHARED_PAGES } from '../shared/shared-pages';

const quizStackNavLink = {
  quiz_page: QuizPage,
  quiz_challenge: QuizChallenge,
  host_page: HostPage,
  quiz_commitment: QuizCommitment,
  pool_members: PoolMembers,
  pin: Pin,
  contribution_page: ContributionDashboardPage,
  creator_library: CreatorLibrary,
  reviewer_library: CreatorLibrary,
  creator_topics: CreatorTopics,
  creator_questions: CreatorQuestions,
  creator_add_question: CreatorAddQuestion,
  creator_add_topic: CreatorAddTopic,
  creator_add_category: CreatorAddTopic,
  creator_question_note: CreatorQuestionNote,
  translate_page: TranslatePage,
  check_translations: CheckTranslations,
};

export const QuizStack = () => (
  <NavigationStack
    additionalNavLinks={[SHARED_PAGES]}
    id="quiz-stack"
    navLink={quizStackNavLink}
    entry="quiz_page"
    syncHistory
    transition="slide"
    persist
  />
);


