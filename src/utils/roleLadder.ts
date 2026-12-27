// The public role ladder (fetch_role_ladder_public) and how to say, in words, how a role is reached.
// Roles are earned, not bought (ACADEMIX_PLAN Part VIII §3); requirements are server config
// (role_requirements), so nothing here hardcodes a threshold.

export type RoleRoute = 'RoleRoute.signup' | 'RoleRoute.earn' | 'RoleRoute.verify' | 'RoleRoute.invite';

export interface PublicRoleRule { kind: string; min: number }

export interface PublicLadderRole {
  roles_id: string;
  roles_checker: string;
  roles_level: number;
  roles_identity: string;
  roles_perks: string[];
  role_route: RoleRoute;
  role_rules: PublicRoleRule[];
}

type Translate = (key: string, params?: Record<string, string | number>) => string;

/** "50 correct answers, 70% accuracy". A kind with no wording is left out rather than shown raw. */
export function describeRules(rules: PublicRoleRule[] | null | undefined, t: Translate): string {
  return (rules ?? [])
    .map((r) => {
      const key = `rule_short_${r.kind}`;
      const text = t(key, { n: Number(r.min).toLocaleString() });
      return text === key ? '' : text;
    })
    .filter(Boolean)
    .join(', ');
}

/** One line on how a role is reached, for lists that show every role. */
export function describeRoute(role: PublicLadderRole, t: Translate): string {
  const rules = describeRules(role.role_rules, t);
  switch (role.role_route) {
    case 'RoleRoute.signup': return t('roles_signup_base');
    case 'RoleRoute.earn': return rules ? t('roles_route_earn', { rules }) : t('roles_section_earn');
    case 'RoleRoute.verify': return rules ? t('roles_route_verify_after', { rules }) : t('roles_section_verify');
    case 'RoleRoute.invite': return t('roles_section_invite');
    default: return '';
  }
}

/** What a person's role is called, from its code ('Roles.translator'). One made after this was written is still named, from the code itself. */
export function roleName(checker: string | null | undefined, t: Translate, locale?: string): string {
  const code = (checker ?? '').split('.').pop() ?? '';
  if (!code) return '';
  const key = `role_${code}`, said = t(key);
  return said === key ? displayRoleName(code.replaceAll('_', ' ').toUpperCase(), locale) : said;
}

/** Role names are stored in capitals ("ACADEMIC INSTITUTION"); show them in sentence case
 *  ("Academic institution"). A name that is not all capitals is left as written. */
export function displayRoleName(name: string | null | undefined, locale?: string): string {
  const s = (name ?? '').trim();
  if (!s || s !== s.toLocaleUpperCase(locale)) return s;
  const lower = s.toLocaleLowerCase(locale);
  return lower.charAt(0).toLocaleUpperCase(locale) + lower.slice(1);
}
