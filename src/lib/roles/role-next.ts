import type { RoleRoute } from '@/utils/roleLadder';

/** The caller's ladder, as `get_role_ladder` gives it. The server decides every rule and who may ask; nothing here does. */
export interface RoleRule { kind: string; target: number; current: number; met: boolean }
export interface LadderRole {
  roles_id: string; roles_checker: string; roles_level: number; roles_identity: string;
  role_route: RoleRoute; role_rules: RoleRule[]; role_is_current: boolean; role_eligible: boolean;
}
export interface RoleLadder {
  current_roles_id: string; current_role_active: boolean; metrics: Record<string, number>;
  pending_request: { role_requests_id: string; roles_id: string; role_requests_created_at: string } | null;
  roles: LadderRole[];
}

/** The three ways to a role, in the order the switch shows them. The one everyone starts with stands with the earned ones. */
export const WAYS = ['earn', 'verify', 'invite'] as const;
export type RoleWay = (typeof WAYS)[number];
export const wayOf = (r: Pick<LadderRole, 'role_route'>): RoleWay => (r.role_route === 'RoleRoute.verify' ? 'verify' : r.role_route === 'RoleRoute.invite' ? 'invite' : 'earn');

export const ruleShare = (r: RoleRule) => (r.target > 0 ? Math.min(1, Math.max(0, r.current / r.target)) : 1);
const share = (r: LadderRole) => (r.role_rules.length ? r.role_rules.reduce((n, x) => n + ruleShare(x), 0) / r.role_rules.length : 0);

/** The role to go for next: one earned from the record, above the role they have, and the nearest to done. None: nothing left to earn. */
export function nextRole(roles: LadderRole[]): LadderRole | null {
  const level = roles.find((r) => r.role_is_current)?.roles_level ?? 0;
  const ahead = roles.filter((r) => r.role_route === 'RoleRoute.earn' && !r.role_is_current && r.roles_level > level);
  return ahead.sort((a, b) => Number(b.role_eligible) - Number(a.role_eligible) || share(b) - share(a) || a.roles_level - b.roles_level)[0] ?? null;
}
