/**
 * The drawn picture that suits a topic by its name ("Champions League" is football), so a topic without its own image never shows
 * bare initials. The first line that matches wins; anything else is the world. The app has the same lines (feed_rules.dart).
 */
const LINES: [scene: string, words: string][] = [
  ['football', 'football|soccer|ball|league|afcon|world cup|sport|athlet|olympic|basketball|champion|foot|joueur'],
  ['music', 'music|musique|song|afrobeat|artist|album|singer|chanson|guitar|danc'],
  ['food', 'food|cook|kitchen|jollof|recipe|cuisine|nutrition|soup|aliment'],
  ['maths', 'math|algebra|geometr|number|calcul|arithm|statisti|nombre'],
  ['tech', 'tech|comput|phone|telephone|internet|software|coding|program|ordinateur|digital|numerique|ai\\b|apps?\\b'],
  ['money', 'money|naira|business|bank|banque|econom|commerc|account|market|financ|price|prix|argent|invest|trad(e|ing)'],
  ['science', 'scien|biolog|chemi|chimie|physi|space|espace|planet|health|sante|medic|body|anatom|nurs'],
  ['words', 'english|anglais|languag|langue|literatur|litterature|book|livre|grammar|spelling|vocab|poe(m|t)|novel|univers|school|ecole|educat|student'],
  ['nature', 'natur|animal|plant|farm|ferme|agri|bird|wildlife|environ|crop'],
  ['skills', 'skill|cars?\\b|driv|road|home|safety|repair|life|vie\\b|conduite|vehicle|cloth|fashion|beauty'],
  ['nigeria', 'nigeria|naija|lagos|abuja|states?\\b|civic|govern|yoruba|igbo|hausa|independ|constitut|politi|cultur'],
  ['world', 'world|monde|geograph|africa|afrique|countr|pays\\b|capital|continent|travel|map|carte'],
  ['nigeria', 'histor|histoire'],
];
const TESTS = LINES.map(([scene, words]) => [scene, new RegExp(`\\b(${words})`)] as const);

export function topicScene(name: string | null | undefined): string {
  const plain = (name ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  return TESTS.find(([, words]) => words.test(plain))?.[0] ?? 'world';
}
