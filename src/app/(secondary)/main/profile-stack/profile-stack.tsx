'use client';

import PrizeChecks from "./prize-checks/prize-checks";
import AnswerReports from "./answer-reports/answer-reports";
import GrowthStats from "./growth-stats/growth-stats";
import QuestionBank from "./question-bank/question-bank";
import QuestionBankReview from "./question-bank/question-bank-review";
import FeedCheck from './feed-check/feed-check';
import VerifyChecks from './verify-checks/verify-checks';
import MoneyRewards from './money-rewards/money-rewards';
import AdvertReview from './advert-review/advert-review';
import PictureDesk from './picture-desk/picture-desk';
import PictureChoice from './picture-desk/picture-choice';
import styles from './profile-stack.module.css';
import { useNav } from "@academix-admin/navigation-stack";
import NavigationStack from "@academix-admin/navigation-stack";
import ProfilePage from "./profile-page/profile-page";
import EditProfile from "./edit-profile/edit-profile";
import SecurityPage from "./security-page/security-page";
import SecurityVerification from "./security-verification/security-verification";
import SecurityOtp from "./security-otp/security-otp";
import PinManagement from "./pin-management/pin-management";
import PasswordManagement from "./password-management/password-management";
import AboutPage from "../shared/about-page/about-page";
import HelpPage from "../shared/help-page/help-page";
import RewardsInfo from "../shared/rewards-info/rewards-info";
import RatesPage from "../shared/rates-page/rates-page";
import RulesPage from "../shared/rules-page/rules-page";
import PayoutPage from "../shared/payout-page/payout-page";
import InstructionsPage from "../shared/instructions-page/instructions-page";
import TermsPage from "../shared/terms-page/terms-page";
import PrivacyPage from "../shared/privacy-page/privacy-page";
import RolesPage from "./roles-page/roles-page";
import Pin from "../shared/pin/pin";
import NewProfilePage from "../shared/new-profile-page/new-profile-page";
import ViewTransactionPage from "../shared/view-transaction-page/view-transaction-page";
import GiveBackPage from "./giveback-page/giveback-page";
import DeviceSessions from "./device-sessions/device-sessions";
import { SHARED_PAGES } from '../shared/shared-pages';


const profileStackNavLink = {
  profile_page: ProfilePage,
  edit_profile: EditProfile,
  about_page: AboutPage,
  rewards_info: RewardsInfo,
  rates_page: RatesPage,
  rules_page: RulesPage,
  payout_page: PayoutPage,
  help_page: HelpPage,
  instructions_page: InstructionsPage,
  security_page: SecurityPage,
  security_verification: SecurityVerification,
  security_otp: SecurityOtp,
  pin_mangement: PinManagement,
  password_management: PasswordManagement,
  privacy_page: PrivacyPage,
  terms_page: TermsPage,
  roles_page: RolesPage,
  pin: Pin,
  new_profile: NewProfilePage,
  view_transaction: ViewTransactionPage,
  giveback_page: GiveBackPage,
  device_sessions: DeviceSessions,
  prize_checks: PrizeChecks,
  answer_reports: AnswerReports,
  growth_stats: GrowthStats,
  question_bank: QuestionBank,
  question_bank_review: QuestionBankReview,
  money_rewards: MoneyRewards,
  advert_review: AdvertReview,
  picture_desk: PictureDesk,
  picture_choice: PictureChoice,
  feed_check: FeedCheck,
  verify_checks: VerifyChecks,
};

export const ProfileStack = () => (
  <NavigationStack
    additionalNavLinks={[SHARED_PAGES]}
    id="profile-stack"
    navLink={profileStackNavLink}
    entry="profile_page"
    syncHistory
    transition="slide"
    persist
  />
);


