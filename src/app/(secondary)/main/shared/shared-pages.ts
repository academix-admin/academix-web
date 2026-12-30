// Pages every tab can push into its own stack (store-manager's RECORD_PAGES pattern, USAGE_PATTERN "Share one map
// through additionalNavLinks"): advertising, its top up and the earning pages are one push from anywhere, so nobody
// switches tabs mid-task (owner, 24 Dec 2026). ONLY APPEND: the URL names a route by its position in the merged map.
import TopUpPage from '../payment-stack/top-up-page/top-up-page';
import Pin from './pin/pin';
import NewProfilePage from './new-profile-page/new-profile-page';
import WatchEarn from '../rewards-stack/earn/watch-earn';
import HuntsPage from '../rewards-stack/earn/hunts-page';
import AdvertisePage from './ads/advertise-page';
import MyAdverts from './ads/my-adverts';
import AdvertDetail from './ads/advert-detail';
import GiftCodes from './ads/gift-codes';
import GiftMake from './ads/gift-make';
import CheckAnswers from './ads/check-answers';
import PlayCredit from '../payment-stack/play-credit/play-credit';
import QuizCommitment from '../quiz-stack/quiz-commitment/quiz-commitment';
import QuizChallenge from '../quiz-stack/quiz-challenge/quiz-challenge';
import PoolMembers from '../quiz-stack/pool-members/pool-members';
import SecurityVerification from '../profile-stack/security-verification/security-verification';
import SecurityOtp from '../profile-stack/security-otp/security-otp';
import ViewTransactionPage from './view-transaction-page/view-transaction-page';
import QuizResultPage from './quiz-result-page/quiz-result-page';
import HostPage from '../quiz-stack/host-page/host-page';
import FeedPlay from '../quiz-stack/feed-play/feed-play';
import FeedSearch from '../quiz-stack/feed-search/feed-search';
import FeedSaved from '../quiz-stack/feed-saved/feed-saved';
import FeedMake from '../home-stack/share-maker/feed-make';
import GetVerified from './get-verified/get-verified';
import ShareMaker from '../home-stack/share-maker/share-maker';
import ShareGroups from '../home-stack/share-groups/share-groups';
import ShareGroupPage from '../home-stack/share-groups/share-group';
import SharePreview from '../home-stack/share-preview/share-preview';
import WithdrawPage from '../payment-stack/withdraw-page/withdraw-page';
import PinManagement from '../profile-stack/pin-management/pin-management';
import ConfirmPhone from '../profile-stack/confirm-phone/confirm-phone';
import EditProfile from '../profile-stack/edit-profile/edit-profile';
import SecurityPage from '../profile-stack/security-page/security-page';
import PasswordManagement from '../profile-stack/password-management/password-management';
import DeviceSessions from '../profile-stack/device-sessions/device-sessions';
import HelpAnswerPage from './help/help-answer';
import HelpMessagesPage from './help/help-messages';
import HelpTalkPage from './help/help-talk';
import HelpWritePage from './help/help-write';
import HelpDeskPage from './help-desk/help-desk';
import HelpDeskTalkPage from './help-desk/help-desk-talk';
import HelpTeamPage from './help-desk/help-team';

export const SHARED_PAGES = {
  top_up_page: TopUpPage,
  pin: Pin,
  new_profile: NewProfilePage,
  watch_earn: WatchEarn,
  hunts_page: HuntsPage,
  advertise_page: AdvertisePage,
  my_adverts: MyAdverts,
  advert_detail: AdvertDetail,
  gift_codes: GiftCodes,
  gift_make: GiftMake,
  check_answers: CheckAnswers,
  // 25 Dec 2026 (Part X): a game and everything joining one needs, so any tab can open it in place.
  play_credit: PlayCredit,
  quiz_commitment: QuizCommitment,
  quiz_challenge: QuizChallenge,
  pool_members: PoolMembers,
  security_verification: SecurityVerification,
  security_otp: SecurityOtp,
  pin_mangement: PinManagement,
  // What a notification opens, over the notifications page.
  view_transaction: ViewTransactionPage,
  quiz_result_page: QuizResultPage,
  // The quiz feed (Part XI): a quiz, search and making one open over whatever you were doing.
  feed_play: FeedPlay,
  feed_search: FeedSearch,
  feed_make: FeedMake,
  host_page: HostPage,
  feed_saved: FeedSaved,
  // The round seal: from Profile, or from the notification that answers it.
  get_verified: GetVerified,
  // A class, a family, a team, and a quiz only they see: opened from Contribute (27 Dec 2026).
  share_maker: ShareMaker,
  share_groups: ShareGroups,
  share_group: ShareGroupPage,
  share_preview: SharePreview,
  // A withdrawal that did not go through is tried again from its own page, wherever that was opened.
  withdraw_page: WithdrawPage,
  // The notice that a PIN was reset opens Security, and what it leads to.
  security_page: SecurityPage,
  password_management: PasswordManagement,
  device_sessions: DeviceSessions,
  edit_profile: EditProfile,
  // The help centre, from Help, a payment or a notification; and the desk, which a notification opens for an agent.
  help_write: HelpWritePage,
  help_talk: HelpTalkPage,
  help_messages: HelpMessagesPage,
  help_answer: HelpAnswerPage,
  help_desk: HelpDeskPage,
  help_desk_talk: HelpDeskTalkPage,
  help_team: HelpTeamPage,
  // The phone number, wherever a page needs it proved: a gift, a hunt, an advert, tonight's game, a withdrawal.
  confirm_phone: ConfirmPhone,
};
