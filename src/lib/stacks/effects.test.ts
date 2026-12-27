import { beforeEach, describe, expect, it } from 'vitest';
import { StateStack, getDefaultStorage } from '@academix-admin/state-stack';
import { advertChanged, categoryAdded, friendMoved, giftEnded, giftMade, groupLeft, groupMade, huntCodeFound, iChanged, moneyMoved, questionAdded, quizCommented, quizGone, quizMade, quizMarked, quizPlayed, topicAdded, topicKept, walk } from './effects';
import type { Friend } from '@/lib/friends/friends-service';

/* eslint-disable @typescript-eslint/no-explicit-any */
const S = 'secondary_flow';
const hold = (key: string, value: unknown, scope = S) => { void StateStack.core.setState(scope, key, value, false, getDefaultStorage()); };
const see = (key: string, scope = S): any => StateStack.core.dehydrate()[scope]?.[key];
const quiz = (id: string, over = {}) => ({ id, code: `c-${id}`, title: id, likes: 3, plays: 7, comments: 1, liked: false, saved: false, played: false, maker: { id: 'maker', username: '@old', name: 'Old', image: null }, ...over });
const card = (id: string) => ({ ...quiz(id), why: [], again: false, question: { id: `q-${id}`, body: 'What?', options: [{ id: 'o', body: 'x' }] } });

beforeEach(async () => { await StateStack.core.clearScope(S); await StateStack.core.clearScope('public_flow'); });

describe('what a change changes, on every page at once', () => {
  it('a like and a save show on the feed, the lists, search and the open quiz, and put back', () => {
    hold('feed:me:en:you', { cards: [card('a'), card('b')], at: 0 });
    hold('public-feed:play:en', { cards: [card('a')] }, 'public_flow');
    hold('feed-list:en:maker:maker', { data: { quizzes: [quiz('a')], before: null }, state: 'ready' });
    hold('feed-list:en:saved:', { data: { quizzes: [quiz('z', { saved: true })], before: null }, state: 'ready' });
    hold('feed-quiz:a:en', { data: { quiz: quiz('a'), answers: [] }, state: 'ready' });
    hold('feed-search:en:', { data: { quizzes: [quiz('a')], people: [] }, state: 'ready' });
    quizMarked(card('a') as any, 'like', true);
    expect(see('feed:me:en:you').cards.map((c: any) => [c.liked, c.likes])).toEqual([[true, 4], [false, 3]]);
    expect(see('public-feed:play:en', 'public_flow').cards[0].likes).toBe(4);
    expect(see('feed-list:en:maker:maker').data.quizzes[0].liked).toBe(true);
    expect(see('feed-quiz:a:en').data.quiz.likes).toBe(4);
    expect(see('feed-search:en:').data.quizzes[0].likes).toBe(4);
    quizMarked(card('a') as any, 'like', true);
    expect(see('feed-quiz:a:en').data.quiz.likes).toBe(4);
    quizMarked(card('a') as any, 'like', false);
    expect(see('feed-quiz:a:en').data.quiz.likes).toBe(3);

    quizMarked(card('a') as any, 'save', true);
    const saved = see('feed-list:en:saved:').data.quizzes;
    expect(saved.map((q: any) => q.id)).toEqual(['a', 'z']);
    expect(saved[0].question).toBeUndefined();
    quizMarked(card('a') as any, 'save', false);
    expect(see('feed-list:en:saved:').data.quizzes.map((q: any) => q.id)).toEqual(['z']);
  });
  it('a play counts once, a comment counts, and one put away leaves the lists but not the feed', () => {
    hold('feed:me:en:you', { cards: [card('a')] });
    hold('feed-search:en:', { data: { quizzes: [quiz('a'), quiz('b')], people: [] } });
    quizPlayed('a'); quizPlayed('a'); quizCommented('c-a');
    expect(see('feed:me:en:you').cards[0]).toMatchObject({ played: true, plays: 8, comments: 2 });
    quizGone('a');
    expect(see('feed-search:en:').data.quizzes.map((q: any) => q.id)).toEqual(['b']);
    expect(see('feed:me:en:you').cards).toHaveLength(1);
  });
  it('money leaves and comes back everywhere it is shown, never below zero', () => {
    hold('userBalance', { usersId: 'me', usersBalanceAmount: 1000 });
    hold('ad-dashboard', { wallet: 1000, account: { balance: 50 }, adverts: [{ campaign_id: 'c', status: 'live' }] });
    hold('gift-codes', { wallet: 1000, gifts: [] });
    hold('play-credit', { balance: 10, credits: [] });
    moneyMoved({ wallet: -300, adverts: 300 });
    giftMade({ gift_id: 'g', code: 'HELLO', message: null, unit: 50, max_claims: 4, min_age: 0, my_country: false, days: 7, total: 200 });
    expect(see('userBalance').usersBalanceAmount).toBe(500);
    expect(see('ad-dashboard')).toMatchObject({ wallet: 500, account: { balance: 350 } });
    expect(see('gift-codes')).toMatchObject({ wallet: 500, gifts: [{ gift_id: 'g', status: 'live', claims: 0 }] });
    giftEnded('g', 150);
    expect(see('gift-codes')).toMatchObject({ wallet: 650, gifts: [{ status: 'ended', returned: 150 }] });
    moneyMoved({ credit: 5 });
    expect(see('play-credit').balance).toBe(15);
    moneyMoved({ wallet: -9999 });
    expect(see('userBalance').usersBalanceAmount).toBe(0);
    advertChanged('c', { status: 'paused' });
    expect(see('ad-dashboard').adverts[0].status).toBe('paused');
  });
  it('a value never read, or one that failed, is left alone', () => {
    hold('gift-codes', 'failed'); hold('userBalance', null);
    moneyMoved({ wallet: 100, credit: 5 });
    expect(see('gift-codes')).toBe('failed');
    expect(see('userBalance')).toBeNull();
    expect(see('play-credit')).toBeUndefined();
  });
  it('a hunt code is found once', () => {
    hold('hunts-list', { hunts: [{ hunt_id: 'h', title: 'Xmas', found: 0, total: 2, codes: [{ hint: 'one', found: false, left: 3 }, { hint: 'two', found: false, left: 3 }] }] });
    huntCodeFound('Xmas', 'one', 50);
    expect(see('hunts-list').hunts[0]).toMatchObject({ found: 1, codes: [{ found: true, left: 2 }, { found: false, left: 3 }] });
  });
  it('a new name is on every card of yours and nobody else’s', () => {
    hold('feed:me:en:you', { cards: [{ ...card('a'), maker: { id: 'me', username: '@old', name: 'Old', image: null } }, card('b')] });
    hold('host-page:me', { host: { users_id: 'me', users_names: 'Old', users_username: '@old', users_image: null } });
    hold('share-groups', [{ group_id: 'g', mine: true, host: { users_username: '@old' } }, { group_id: 'h', mine: false, host: { users_username: '@them' } }]);
    iChanged('me', { username: '@new' }); iChanged('me', { names: 'New Name', image: 'p.jpg' });
    expect(see('feed:me:en:you').cards.map((c: any) => c.maker.username)).toEqual(['@new', '@old']);
    expect(see('feed:me:en:you').cards[0].maker).toMatchObject({ name: 'New Name', image: 'p.jpg' });
    expect(see('host-page:me').host).toMatchObject({ users_names: 'New Name', users_username: '@new', users_image: 'p.jpg' });
    expect(see('share-groups').map((g: any) => g.host.users_username)).toEqual(['@new', '@them']);
  });
  it('a question added is first in its topic and counted on the topics page', () => {
    hold('creatorQuestions:t', { yours: [], others: [], moreYours: false, moreOthers: false });
    hold('creatorTopics:cat', { yours: [{ topicsId: 't', yours: 4 }], others: [{ topicsId: 'u', yours: 1 }] });
    hold('get_my_work:me', { data: { made: 4, waiting: 1, live: 3 }, failed: false });
    questionAdded('t', { id: 'q', text: 'What?', type: 'One answer', seconds: 20 });
    expect(see('get_my_work:me').data).toEqual({ made: 5, waiting: 2, live: 3 });
    expect(see('creatorQuestions:t').yours[0]).toMatchObject({ id: 'q', approval: 'Approval.pending' });
    expect(see('creatorTopics:cat').yours[0].yours).toBe(5);
    expect(see('creatorTopics:cat').others[0].yours).toBe(1);
  });
  it('friends move between the lists and the counts follow', () => {
    const f = { users_id: 'f', names: 'Ada', status: 'pending', incoming: true } as Friend;
    const counts = { friends: 2, requests: 1, invited: 0 };
    hold('friends:me:requests', { data: { rows: [f], more: false, counts } });
    hold('friends:me:friends', { data: { rows: [], more: false, counts } });
    friendMoved('me', f, 'friends');
    expect(see('friends:me:requests').data).toMatchObject({ rows: [], counts: { friends: 3, requests: 0 } });
    expect(see('friends:me:friends').data.rows[0]).toMatchObject({ users_id: 'f', status: 'active' });
  });
  it('groups, quizzes in them, and a kept topic', () => {
    hold('share-groups', []); hold('share-group:g', { group_id: 'g', quizzes: [] }); hold('share-mine:me', { data: [], loading: false });
    groupMade({ group_id: 'g', name: 'Class 3B', code: 'ABC' }, null);
    quizMade({ quiz_id: 'q', code: 'zz', title: 'Maths', groupId: 'g' });
    expect(see('share-groups')[0]).toMatchObject({ name: 'Class 3B', quizzes: 1, members: 1 });
    expect(see('share-group:g').quizzes[0]).toMatchObject({ quiz_id: 'q', played: false });
    expect(see('share-mine:me').data[0].code).toBe('zz');
    groupLeft('g');
    expect(see('share-groups')).toEqual([]);
    hold('public_quizModels', [{ topicsId: 't', topicIsPersonalised: false }]);
    topicKept('t', true);
    expect(see('public_quizModels')[0].topicIsPersonalised).toBe(true);
  });
  it('a category, a topic and a question show in the library with nothing read again', () => {
    const c = (id: string, over = {}) => ({ topicCategoryId: id, topicCategoryIdentity: id, topicCategoryImageUrl: null, topicsCount: 0, questionsCount: 0, ...over });
    hold('creatorCategories', { yours: [c('old')], others: [], moreYours: false, moreOthers: false });
    hold('creatorTopics:new', { yours: [], others: [], moreYours: false, moreOthers: false });
    hold('creatorTopics:old', { yours: [], others: [], moreYours: false, moreOthers: false });
    categoryAdded(c('new'));
    categoryAdded({ topicCategoryId: 'new', topicCategoryImageUrl: 'https://x/p.jpg' });
    topicAdded('new', { topicsId: 'tp', image: null, identity: 'Finals', yours: 0 });
    questionAdded('tp', { id: 'q', text: 'Who?', type: 'one_choice', seconds: 20 });
    expect(see('creatorCategories').yours).toEqual([c('new', { topicCategoryImageUrl: 'https://x/p.jpg', topicsCount: 1, questionsCount: 1 }), c('old')]);
    expect(see('creatorTopics:new').yours[0].yours).toBe(1);
  });
  it('nothing to change is the same object, so nothing redraws', () => {
    const v = { a: [{ id: 1 }], b: null };
    expect(walk(v, (o) => o.id === 2, (o) => ({ ...o }))).toBe(v);
  });
});
