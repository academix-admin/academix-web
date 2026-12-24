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
import CheckAnswers from './ads/check-answers';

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
  check_answers: CheckAnswers,
};
