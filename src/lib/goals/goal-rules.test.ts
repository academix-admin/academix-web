import { describe, expect, it } from 'vitest';
import { collected, fullness, isDone, isReady, left, nearest, nextStep, ofKind, readGoals, waiting, type Goal } from './goal-rules';

const goal = (more: Partial<Goal>): Goal => ({ key: 'd', kind: 'day', steps: [10], stars: [10], go: 'feed', have: 0, reached: 0, got: 0, picture: 'target', secret: false, title: 'Ten right', line: 'x', ...more });
const medal = (more: Partial<Goal>) => goal({ key: 'b', kind: 'badge', steps: [25, 250, 1000, 5000], stars: [20, 50, 120, 300], ...more });
const all = (...goals: Goal[]) => ({ stars: 100, dayEnds: '', weekEnds: '', goals });

describe('missions and medals', () => {
  it('reads what the server says and leaves out what it cannot read', () => {
    const good = { ...goal({}), have: 4 };
    const s = readGoals({ status: 'Goals.ok', stars: 30, day_ends: 'a', week_ends: 'b', goals: [good, { ...good, kind: 'season' }, { ...good, steps: [1, 2] }, null] });
    expect(s?.goals).toHaveLength(1); expect(s?.stars).toBe(30); expect(s?.goals[0].have).toBe(4);
    for (const x of [null, 'x', { status: 'Goals.sign_in' }, { status: 'Goals.ok' }]) expect(readGoals(x)).toBeNull();
  });
  it('two medals reached together are collected together', () => {
    const m = medal({ have: 300, reached: 2 });
    expect(isReady(m)).toBe(true); expect(waiting(m)).toBe(70);
    const s = collected(all(m, goal({ have: 10, reached: 1 })), 'b');
    expect(s.stars).toBe(170); expect(s.goals[0].got).toBe(2); expect(s.goals[1].got).toBe(0);
    expect(collected(s, 'b')).toBe(s);
    expect(collected(all(m, goal({ have: 10, reached: 1 }))).stars).toBe(180);
  });
  it('the ring fills to the next step and stays full at the end', () => {
    expect(fullness(medal({ have: 125, reached: 1 }))).toBe(0.5); expect(nextStep(medal({ have: 125, reached: 1 }))).toBe(250);
    expect(fullness(medal({ have: 9000, reached: 4 }))).toBe(1); expect(nextStep(medal({ have: 9000, reached: 4 }))).toBe(5000);
    // a like taken back after the medal: still won, never below empty
    expect(fullness(medal({ have: 0, reached: 1, got: 1 }))).toBe(0);
  });
  it('first steps go when all are collected; a finished day stays', () => {
    const done = { reached: 1, got: 1 };
    expect(ofKind(all(goal({ kind: 'start', ...done })), 'start')).toEqual([]);
    expect(ofKind(all(goal({ kind: 'start', ...done }), goal({ kind: 'start' })), 'start')).toHaveLength(2);
    expect(ofKind(all(goal(done)), 'day')).toHaveLength(1); expect(isDone(goal(done))).toBe(true);
  });
  it('ready medals first, then the nearest, secrets last', () => {
    const order = nearest([medal({ key: 'secret', secret: true }), medal({ key: 'far', have: 1 }), medal({ key: 'near', have: 20 }), medal({ key: 'ready', have: 25, reached: 1 }), medal({ key: 'done', reached: 4, got: 4 })]).map((g) => g.key);
    expect(order).toEqual(['ready', 'near', 'far', 'secret', 'done']);
  });
  it('says the time left in the unit people use', () => {
    const at = Date.parse('2026-12-28T12:00:00Z');
    expect(left('2026-12-28T23:00:00Z', at)).toEqual({ n: 11, unit: 'hour' }); expect(left('2026-12-28T12:20:30Z', at)).toEqual({ n: 21, unit: 'minute' });
    expect(left('2026-12-28T11:00:00Z', at)).toEqual({ n: 1, unit: 'minute' }); expect(left('2027-01-01T12:00:00Z', at)).toEqual({ n: 4, unit: 'day' });
  });
});
