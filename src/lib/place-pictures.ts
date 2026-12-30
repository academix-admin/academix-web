/**
 * Which picture stands where. A page names its place, never a file, so a place can be given another picture here, or by staff on
 * the "Pictures and sounds" page (components/PlacePicture), without touching the page. The pictures are drawn by scripts/place-pictures.mjs: about 3 KB each, moving on their own.
 */
const DRAWN = ['answer', 'exchange', 'gift', 'group', 'podium', 'practise', 'scales', 'send', 'steps', 'story', 'write'] as const;
type Drawn = (typeof DRAWN)[number];

const PLACES = {
  guide_play: 'answer', guide_about: 'group', guide_payout: 'podium', guide_rates: 'exchange', guide_rewards: 'gift', guide_rules: 'scales',
  front_answer: 'answer', front_make: 'send', front_practise: 'practise', front_prize: 'podium', front_rewards: 'gift', front_earn: 'write', front_group: 'group', front_fair: 'scales', front_story: 'story',
  roles: 'steps',
} satisfies Record<string, Drawn>;
export type Place = keyof typeof PLACES;
export const PLACE_KEYS = Object.keys(PLACES) as Place[];
export const placePicture = (place: Place) => `/pictures/${PLACES[place]}.svg`;
