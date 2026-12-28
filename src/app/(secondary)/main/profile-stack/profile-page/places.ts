/**
 * Every place Profile leads to, in the order it shows them. Presentation only: each page asks the server again who may see it.
 * The app's twin is places.dart; change both together.
 */
export type Place = { page: string; label: string; note?: string; icon: string };
export type PlaceGroup = { id: 'account' | 'team' | 'how' | 'help'; title: string; places: Place[] };
export type Tile = Place & { tone: 'green' | 'plum' | 'blue' | 'amber' };

/** What belongs to the person: the four bright tiles. */
export const tilesFor = ({ feed }: { feed: boolean }): Tile[] => [
  { page: 'play_credit', label: 'pcr_title', icon: 'ticket', tone: 'green' },
  ...(feed ? [{ page: 'feed_saved', label: 'fd_saved_title', icon: 'saved', tone: 'plum' } as const] : []),
  { page: 'gift_codes', label: 'gift_title', icon: 'gift', tone: 'blue' },
  { page: 'my_adverts', label: 'pr_my_adverts', icon: 'megaphone', tone: 'amber' },
];

export const groupsFor = ({ feed, administrator, agent = false }: { feed: boolean; administrator: boolean; agent?: boolean }): PlaceGroup[] => [
  {
    id: 'account', title: 'pf_account', places: [
      { page: 'security_page', label: 'security', note: 'pf_security_note', icon: 'lock' },
      { page: 'device_sessions', label: 'devices_sessions', note: 'pf_devices_note', icon: 'device' },
      ...(feed ? [{ page: 'get_verified', label: 'vf_title', note: 'pf_verified_note', icon: 'seal' }] : []),
    ],
  },
  // An agent of the help centre who is not an administrator has one page: the desk.
  ...(agent && !administrator ? [{ id: 'team' as const, title: 'pf_team', places: [{ page: 'help_desk', label: 'hd_title', icon: 'message' }] }] : []),
  // 5.4f (owner, 22 Dec): administrators decide held prizes and the rest; the server checks the role again.
  ...(administrator ? [{
    id: 'team' as const, title: 'pf_team', places: [
      { page: 'help_desk', label: 'hd_title', icon: 'message' },
      ...(feed ? [{ page: 'feed_check', label: 'fd_check_title', icon: 'play' }, { page: 'verify_checks', label: 'vc_title', icon: 'seal' }] : []),
      { page: 'prize_checks', label: 'pc_title', icon: 'trophy' },
      { page: 'answer_reports', label: 'ar_title', icon: 'flag' },
      { page: 'question_bank', label: 'bk_title', icon: 'school' },
      { page: 'advert_review', label: 'ar2_title', icon: 'megaphone' },
      { page: 'picture_desk', label: 'pd_title', icon: 'picture' },
      { page: 'money_rewards', label: 'mr_title', icon: 'cash' },
      { page: 'growth_stats', label: 'gr_title', icon: 'trend' },
    ],
  }] : []),
  {
    id: 'how', title: 'pf_how', places: [
      { page: 'instructions_page', label: 'pf_how_play', icon: 'school' },
      { page: 'rules_page', label: 'pf_how_rules', icon: 'rules' },
      { page: 'payout_page', label: 'pf_how_prizes', icon: 'trophy' },
      { page: 'rates_page', label: 'pf_how_coins', icon: 'cash' },
      { page: 'rewards_info', label: 'pf_how_earn', icon: 'gift' },
    ],
  },
  {
    id: 'help', title: 'pf_help', places: [
      { page: 'help_page', label: 'help_text', note: 'pf_help_note', icon: 'help' },
      { page: 'about_page', label: 'about_us_text', icon: 'about' },
      { page: 'privacy_page', label: 'privacy_policy', icon: 'shield' },
      { page: 'terms_page', label: 'terms_of_service', icon: 'document' },
    ],
  },
];
