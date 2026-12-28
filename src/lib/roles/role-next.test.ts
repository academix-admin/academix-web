import { describe, expect, it } from 'vitest';
import { nextRole, wayOf, type LadderRole } from './role-next';

const role = (id: string, level: number, route: string, rules: [number, number][] = [], more: Partial<LadderRole> = {}): LadderRole => ({
  roles_id: id, roles_checker: `Roles.${id}`, roles_level: level, roles_identity: id, role_route: `RoleRoute.${route}` as LadderRole['role_route'],
  role_rules: rules.map(([current, target], i) => ({ kind: `k${i}`, current, target, met: current >= target })), role_is_current: false, role_eligible: false, ...more });

describe('the next role', () => {
  const me = role('student', 1, 'signup', [], { role_is_current: true });
  it('is the nearest to done, one that can be taken first', () => {
    const creator = role('creator', 2, 'earn', [[40, 50], [80, 70]]), reviewer = role('reviewer', 3, 'earn', [[1, 50]]);
    expect(nextRole([me, reviewer, creator])?.roles_id).toBe('creator');
    expect(nextRole([me, creator, { ...reviewer, role_eligible: true }])?.roles_id).toBe('reviewer');
  });
  it('is never below the role they have, and never one that is checked or by invitation', () => {
    expect(nextRole([role('student', 1, 'signup'), role('creator', 2, 'earn', [[50, 50]]), role('reviewer', 3, 'earn', [], { role_is_current: true }), role('teacher', 4, 'verify'), role('celebrity', 5, 'invite')])).toBeNull();
  });
  it('the starting role stands with the earned ones', () => expect(['signup', 'earn', 'verify', 'invite'].map((r) => wayOf(role('x', 1, r)))).toEqual(['earn', 'earn', 'verify', 'invite']));
});
