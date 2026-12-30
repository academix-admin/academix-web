import { StateStack, getDefaultStorage } from '@academix-admin/state-stack';
import type { FeedQuiz } from '@/lib/feed/feed-rules';
import type { Friend, FriendCounts, FriendPage, FriendTab } from '@/lib/friends/friends-service';
import type { MyShareQuiz, ShareGroup, ShareGroupItem } from '@/lib/share/share-service';

/**
 * WHAT A CHANGE CHANGES, ON EVERY PAGE AT ONCE (owner, 26 Dec 2026).
 *
 * Whoever saves something knows what it changed, so every page that shows it, on screen, under this one or nested in another
 * tab, says the new thing straight away from what this device holds. No page waits for its own read. After that the pages
 * that are open read again behind what they show (`recheck`), and the server's answer is the last word: the same thing, or
 * different when someone else moved it too.
 *
 *   - One function per thing a person does, named for it. A new save calls one of these (or adds one) in the same change.
 *   - A value never read on this device is left alone: a patch corrects what is shown, it never makes a first answer up.
 *   - Only what is known exactly is written. Anything else is `recheck`ed.
 *   - Taps that are saved after (like, save, follow) go through `settle`, whose `paint` calls these.
 *
 * The app's `lib/features/effects.dart` is the same list.
 */
const SCOPE = 'secondary_flow';
/** Kept for the sitting only (their hooks say `persist: false`), so a patch is not written to the device either. */
const MEMORY = /^(feed:|feed-list:|feed-quiz:|feed-search:|share-mine:|public-feed:|help-)/;
type Obj = Record<string, unknown>;
type Which = string | RegExp;

/** Every held value whose key matches takes `change`'s answer. The same object back means nothing to change. */
export function patchHeld<T>(which: Which, change: (held: T) => T, scope = SCOPE): void {
  const held = StateStack.core.dehydrate()[scope] ?? {};
  for (const [key, value] of Object.entries(held)) {
    if (typeof which === 'string' ? key !== which : !which.test(key)) continue;
    if (value === null || value === undefined || value === 'failed') continue;
    const next = change(value as T);
    if (next !== value) void StateStack.core.setState(scope, key, next, !MEMORY.test(key), getDefaultStorage(), false);
  }
}
/** Ask the server again: at once for pages that are open (behind what they show), at the next visit for the rest. */
export function recheck(...keys: string[]): void {
  for (const key of keys) {
    StateStack.core.clearDemanded(SCOPE, key);
    StateStack.core.notify(SCOPE, key);
  }
}
/** A read that did not come back: what is shown stays, and only a page with nothing to show says it failed. */
export function keepHeld<T>(held: T): NonNullable<T> | 'failed' { return held ?? 'failed'; }
/** Change matching objects wherever they sit inside a value. `null` from `change` takes it out of its list. */
export function walk<T>(value: T, is: (o: Obj) => boolean, change: (o: Obj) => Obj | null, depth = 0): T {
  if (value === null || typeof value !== 'object' || depth > 10) return value;
  if (Array.isArray(value)) {
    let moved = false;
    const out: unknown[] = [];
    for (const x of value) {
      const y = x !== null && typeof x === 'object' && !Array.isArray(x) && is(x as Obj) ? change(x as Obj) : walk(x, is, change, depth + 1);
      if (y !== x) moved = true;
      if (y !== null || x === null) out.push(y);
    }
    return (moved ? out : value) as T;
  }
  const o = value as Obj;
  let next: Obj | null = null;
  for (const [k, x] of Object.entries(o)) {
    const y = x !== null && typeof x === 'object' && !Array.isArray(x) && is(x as Obj) ? change(x as Obj) ?? x : walk(x, is, change, depth + 1);
    if (y !== x) (next ??= { ...o })[k] = y;
  }
  return (next ?? value) as T;
}
const n = (v: unknown) => (Number.isFinite(Number(v)) ? Number(v) : 0);
const more = (v: unknown, by: number) => Math.max(0, n(v) + by);

/* ---- money ---- */

/** Coins moved: `wallet` in the balance, `credit` in play credit, `adverts` in the advert account (+ in, - out). */
export function moneyMoved({ wallet = 0, credit = 0, adverts = 0 }: { wallet?: number; credit?: number; adverts?: number }): void {
  if (wallet) {
    patchHeld<Obj>('userBalance', (b) => ({ ...b, usersBalanceAmount: more(b.usersBalanceAmount, wallet) }));
    patchHeld<Obj>('gift-codes', (g) => ({ ...g, wallet: more(g.wallet, wallet) }));
  }
  if (wallet || adverts) {
    patchHeld<{ wallet: number; account: { balance: number } }>('ad-dashboard', (d) => ({ ...d, wallet: more(d.wallet, wallet), account: { ...d.account, balance: more(d.account.balance, adverts) } }));
  }
  if (credit) patchHeld<Obj>('play-credit', (c) => ({ ...c, balance: more(c.balance, credit) }));
  recheck('userBalance', 'gift-codes', 'ad-dashboard', 'play-credit', 'transactionModels');
}
export function giftMade(g: { gift_id: string; code: string; message: string | null; unit: number; max_claims: number; min_age: number; my_country: boolean; days: number; total: number }): void {
  const now = Date.now();
  const { days, total, ...row } = g;
  patchHeld<{ gifts: Obj[] }>('gift-codes', (s) => (s.gifts.some((x) => x.gift_id === g.gift_id) ? s : {
    ...s, gifts: [{ ...row, claims: 0, returned: 0, status: 'live', created_at: new Date(now).toISOString(), expires_at: new Date(now + days * 86_400_000).toISOString() }, ...s.gifts],
  }));
  moneyMoved({ wallet: -total });
}
export function giftEnded(id: string, returned: number): void {
  patchHeld('gift-codes', (s) => walk(s, (o) => o.gift_id === id, (o) => ({ ...o, status: 'ended', returned })));
  moneyMoved({ wallet: returned });
}
export function huntCodeFound(hunt: string, hint: string, reward: number): void {
  patchHeld('hunts-list', (s) => walk(s, (o) => 'hunt_id' in o && o.title === hunt, (o) => ({
    ...o, found: n(o.found) + 1, codes: walk(o.codes, (c) => c.hint === hint && c.found === false, (c) => ({ ...c, found: true, left: more(c.left, -1) })),
  })));
  recheck('hunts-list');
  moneyMoved({ credit: reward });
}
/** Paused, live again, ended, or its words changed. */
export function advertChanged(id: string, to: Record<string, unknown>): void {
  patchHeld('ad-dashboard', (s) => walk(s, (o) => o.campaign_id === id, (o) => ({ ...o, ...to })));
  recheck('ad-dashboard');
}

/* ---- the quiz feed ---- */

const FEEDS = /^(feed|feed-list|feed-quiz|feed-search|public-feed):/;
/** The signed-in feed and the visitor's one (which someone with an account can also be on). */
function patchFeeds(is: (o: Obj) => boolean, change: (o: Obj) => Obj): void {
  for (const scope of [SCOPE, 'public_flow']) patchHeld(FEEDS, (s) => walk(s, is, change), scope);
}
const isQuiz = (id: string) => (o: Obj) => o.id === id && 'liked' in o;

/** Liked or saved, or not any more: every card, list, search result and the saved page. */
export function quizMarked(quiz: Pick<FeedQuiz, 'id'> & Partial<FeedQuiz>, what: 'like' | 'save', on: boolean): void {
  const field = what === 'like' ? 'liked' : 'saved';
  if (what === 'save') {
    patchHeld<{ data: { quizzes: FeedQuiz[] } | null }>(/^feed-list:[^:]*:saved:/, (s) => {
      if (!s.data) return s;
      const has = s.data.quizzes.some((q) => q.id === quiz.id);
      if (on === has || (on && !quiz.maker)) return s;
      // A card carries its question too; the list keeps the quiz alone.
      const row = { ...quiz, saved: true } as Obj;
      delete row.question; delete row.why; delete row.again;
      return { ...s, data: { ...s.data, quizzes: on ? [row as unknown as FeedQuiz, ...s.data.quizzes] : s.data.quizzes.filter((q) => q.id !== quiz.id) } };
    });
  }
  patchFeeds(isQuiz(quiz.id), (o) => (o[field] === on ? o : { ...o, [field]: on, ...(what === 'like' ? { likes: more(o.likes, on ? 1 : -1) } : {}) }));
}
/** They finished it (counted once each): its plays, and "you played this". */
export function quizPlayed(id: string): void {
  patchFeeds(isQuiz(id), (o) => (o.played ? o : { ...o, played: true, plays: n(o.plays) + 1 }));
  goalsMoved();
}
export function quizCommented(code: string): void {
  patchFeeds((o) => o.code === code && 'liked' in o, (o) => ({ ...o, comments: n(o.comments) + 1 }));
}
/** Not interested, reported or taken down: out of the lists and search. The feed drops its own cards still ahead. */
export function quizGone(id: string): void {
  patchHeld(/^feed-(list|search):/, (s) => walk(s, isQuiz(id), () => null));
}
/** A quiz of yours went out: yours, your page, and its group. */
export function quizMade(q: { quiz_id: string; code: string; title: string; groupId: string | null }): void {
  const row: MyShareQuiz = { quiz_id: q.quiz_id, code: q.code, title: q.title, status: 'open', plays: 0, created_at: new Date().toISOString() };
  patchHeld<{ data: MyShareQuiz[] | null }>(/^share-mine:/, (s) => (!s.data || s.data.some((x) => x.quiz_id === q.quiz_id) ? s : { ...s, data: [row, ...s.data] }));
  if (q.groupId) {
    patchHeld<ShareGroup>(`share-group:${q.groupId}`, (g) => (!Array.isArray(g.quizzes) || g.quizzes.some((x) => x.quiz_id === q.quiz_id) ? g : { ...g, quizzes: [{ ...row, played: false }, ...g.quizzes] }));
    patchHeld('share-groups', (s) => walk(s, (o) => o.group_id === q.groupId, (o) => ({ ...o, quizzes: n(o.quizzes) + 1 })));
    recheck(`share-group:${q.groupId}`, 'share-groups');
  }
  for (const key of held(/^feed-list:[^:]*:(mine|maker):/)) recheck(key);
  goalsMoved();
}
const held = (which: RegExp) => Object.keys(StateStack.core.dehydrate()[SCOPE] ?? {}).filter((k) => which.test(k));

/* ---- you ---- */

/** Your name, username or picture, on your quizzes, your page and your groups. (`userData` itself is the profile's.) */
export function iChanged(me: string, to: { username?: string; names?: string; image?: string | null }): void {
  const patch = (o: Obj, keys: [string, string, string]) => {
    const next = { ...o };
    if (to.username !== undefined && keys[0] in o) next[keys[0]] = to.username;
    if (to.names !== undefined && keys[1] in o) next[keys[1]] = to.names;
    if (to.image !== undefined && keys[2] in o) next[keys[2]] = to.image;
    return next;
  };
  patchFeeds((o) => o.id === me && 'username' in o, (o) => patch(o, ['username', 'name', 'image']));
  patchHeld(`host-page:${me}`, (s) => walk(s, (o) => o.users_id === me, (o) => patch(o, ['users_username', 'users_names', 'users_image'])));
  patchHeld(/^share-group/, (s) => walk(s, (o) => o.mine === true && o.host !== null && typeof o.host === 'object', (o) => ({ ...o, host: patch(o.host as Obj, ['users_username', 'users_names', 'users_image']) })));
}
/** A role taken: what it opens is the server's to say, so every page that depends on it asks. */
export function roleChanged(): void { recheck(...held(/^role_ladder:/), 'play-credit', ...held(CONTRIBUTE)); }

/* ---- questions, topics ---- */

/** What Contribute shows: what the role may do, and how the work is doing. */
const CONTRIBUTE = /^(contribute-role|get_my_work):/;

export function questionAdded(topicsId: string, q: { id: string; text: string; type: string; seconds: number; image?: string | null }): void {
  patchHeld<{ yours: Obj[] }>(`creatorQuestions:${topicsId}`, (s) => (!s.yours || s.yours.some((x) => x.id === q.id) ? s
    : { ...s, yours: [{ ...q, image: q.image ?? null, approval: 'Approval.pending', sortCreatedId: '', sortUpdatedId: '' }, ...s.yours] }));
  patchHeld(/^creatorTopics:/, (s) => walk(s, (o) => o.topicsId === topicsId && 'yours' in o, (o) => ({ ...o, yours: n(o.yours) + 1 })));
  const inside = Object.entries(StateStack.core.dehydrate()[SCOPE] ?? {}).find(([k, v]) => k.startsWith('creatorTopics:') && JSON.stringify(v ?? '').includes(topicsId));
  if (inside) countOnCategory(inside[0].slice('creatorTopics:'.length), 'questionsCount');
  patchHeld<{ data: Obj | null }>(/^get_my_work:/, (s) => (s.data ? { ...s, data: { ...s.data, made: n(s.data.made) + 1, waiting: n(s.data.waiting) + 1 } } : s));
  recheck(`creatorQuestions:${topicsId}`, ...held(/^creatorTopics:/), ...held(CONTRIBUTE));
}
/** A topic is in, or its picture arrived after: on its category's page and in the library's counts at once. */
export function topicAdded(categoryId: string, topic: { topicsId: string; image: string | null } & Partial<Obj>): void {
  let fresh = false;
  patchHeld<{ yours: Obj[] }>(`creatorTopics:${categoryId}`, (s) => {
    if (!s.yours) return s;
    fresh = !s.yours.some((x) => x.topicsId === topic.topicsId);
    return { ...s, yours: fresh ? [topic, ...s.yours] : s.yours.map((x) => (x.topicsId === topic.topicsId ? { ...x, ...topic } : x)) };
  });
  if (fresh) countOnCategory(categoryId, 'topicsCount');
  recheck(`creatorTopics:${categoryId}`);
}
/** A category is in, or its picture arrived after: first among yours in the library. */
export function categoryAdded(category: { topicCategoryId: string; topicCategoryImageUrl: string | null }): void {
  patchHeld<{ yours: Obj[] }>('creatorCategories', (s) => ({ ...s, yours: s.yours.some((x) => x.topicCategoryId === category.topicCategoryId)
    ? s.yours.map((x) => (x.topicCategoryId === category.topicCategoryId ? { ...x, topicCategoryImageUrl: category.topicCategoryImageUrl } : x))
    : 'topicCategoryIdentity' in category ? [{ ...category }, ...s.yours] : s.yours }));
  recheck('creatorCategories');
}
/** What is yours in a category, on its picture in the library. */
function countOnCategory(categoryId: string, of: 'topicsCount' | 'questionsCount'): void {
  patchHeld(/^creatorCategories/, (s) => walk(s, (o) => o.topicCategoryId === categoryId && of in o, (o) => ({ ...o, [of]: n(o[of]) + 1 })));
}
export function questionNoteSaved(id: string, explanation: string, source: string): void {
  patchHeld<Obj>(`questionNote:${id}`, (o) => ({ ...o, explanation, source }));
  recheck(`questionNote:${id}`);
}
/** Kept in "Just for you", or not: on every game of this topic. */
export function topicKept(topicsId: string, on: boolean): void {
  patchHeld(/quizModels$/i, (s) => walk(s, (o) => o.topicsId === topicsId && 'topicIsPersonalised' in o, (o) => (o.topicIsPersonalised === on ? o : { ...o, topicIsPersonalised: on })));
}

/* ---- people ---- */

const FRIEND_KEY = (me: string, tab: FriendTab) => `friends:${me}:${tab}`;
type FriendsHeld = { data: FriendPage | null };
/** Asked, accepted, declined, cancelled or removed: the person moves between the three lists and the counts follow. */
export function friendMoved(me: string, f: Friend, to: 'asked' | 'friends' | 'gone'): void {
  const row: Friend = { ...f, status: to === 'friends' ? 'active' : to === 'asked' ? 'pending' : 'none', incoming: false, at: new Date().toISOString(), since: to === 'friends' ? new Date().toISOString() : null };
  const counts = (c: FriendCounts): FriendCounts => ({
    ...c,
    friends: more(c.friends, (to === 'friends' ? 1 : 0) - (f.status === 'active' ? 1 : 0)),
    requests: more(c.requests, (to === 'asked' ? 1 : 0) - (f.status === 'pending' ? 1 : 0)),
  });
  const home: FriendTab | null = to === 'friends' ? 'friends' : to === 'asked' ? 'requests' : null;
  for (const tab of ['friends', 'requests', 'suggested'] as FriendTab[]) {
    patchHeld<FriendsHeld>(FRIEND_KEY(me, tab), (s) => {
      if (!s.data) return s;
      const rows = s.data.rows.filter((x) => x.users_id !== f.users_id);
      return { ...s, data: { ...s.data, counts: counts(s.data.counts), rows: tab === home ? [row, ...rows] : rows } };
    });
    recheck(FRIEND_KEY(me, tab));
  }
  if (to === 'friends') goalsMoved();
}
export function groupMade(g: Pick<ShareGroupItem, 'group_id' | 'name' | 'code'>, host: ShareGroupItem['host']): void {
  patchHeld<ShareGroupItem[]>('share-groups', (s) => (s.some((x) => x.group_id === g.group_id) ? s : [{ ...g, mine: true, members: 1, quizzes: 0, host }, ...s]));
  recheck('share-groups');
}
export function groupLeft(id: string): void {
  patchHeld<ShareGroupItem[]>('share-groups', (s) => (s.some((x) => x.group_id === id) ? s.filter((x) => x.group_id !== id) : s));
  recheck('share-groups');
}

/* ---- rewards ---- */

/** Today was saved: the streak on Rewards, the ratio beside it. */
export function dayKept(): void { recheck('dailyStreaks', 'academixRatioData'); goalsMoved(); }
/** A mission, an achievement or a giveback paid: its own list is the page's; this is the rest. */
export function rewardClaimed(): void { recheck('play-credit', 'academixRatioData'); }
/** The number on the account: `proved` once its owner typed the code. Pages that were waiting for it ask again. */
export function phoneChanged(proved: boolean): void {
  patchHeld<Obj>(/^phone-state:/, (p) => ({ ...p, proved, waiting: null }));
  recheck(...held(/^phone-state:/), 'first-game');
}
/** Something a mission or a medal counts: a quiz played or made, a friend, a like. Asked again, never guessed. */
export function goalsMoved(): void { recheck(...held(/^goals:/)); }
