/**
 * What Contribute puts first for each kind of role (owner, 27 Dec 2026: "all the roles that fit their kind"). Presentation only: whether a
 * person may write or check is the server's answer (`get_role_dashboard`), and every page a tile opens asks the server again.
 * The app's twin is contribute_kinds.dart; change both together.
 */
export type Kind = 'writer' | 'checker' | 'translator' | 'teacher' | 'parent' | 'star' | 'company' | 'school';
export type Job = 'write' | 'post' | 'check' | 'translations' | 'translate' | 'classes' | 'family' | 'team' | 'private' | 'page' | 'treat' | 'credit' | 'advertise';

const KINDS: Record<string, Kind> = {
  'Roles.creator': 'writer', 'Roles.academix_creator': 'writer', 'Roles.manager': 'writer', 'Roles.administrator': 'writer',
  'Roles.reviewer': 'checker', 'Roles.academix_reviewer': 'checker', 'Roles.translator': 'translator', 'Roles.teacher': 'teacher',
  'Roles.parent': 'parent', 'Roles.celebrity': 'star', 'Roles.organization': 'company', 'Roles.academic_institution': 'school',
};
/** A role made after this was written gets the writer's page, less what the server says it may not do. */
export const kindOf = (checker: string): Kind => KINDS[checker] ?? 'writer';

const JOBS: Record<Kind, Job[]> = {
  writer: ['write', 'post', 'check', 'translations'],
  checker: ['check', 'translations', 'write', 'post'],
  translator: ['translate', 'post'],
  teacher: ['classes', 'write', 'post'],
  parent: ['family', 'private'],
  star: ['post', 'page', 'treat', 'write'],
  company: ['team', 'credit', 'advertise', 'write'],
  school: ['classes', 'write', 'advertise', 'post'],
};
const has = (kind: Kind, job: Job) => JOBS[kind].includes(job);

export function jobsFor(checker: string, may: { writes: boolean; checks: boolean; translations?: number }): Job[] {
  return JOBS[kindOf(checker)].filter((j) => (j === 'write' ? may.writes : j === 'check' ? may.checks : j === 'translations' ? may.checks && (may.translations ?? 0) > 0 : true));
}
/** Writing questions is part of this role's work, so how they are doing belongs on the page. */
export const writesQuestions = (checker: string, writes: boolean) => writes && has(kindOf(checker), 'write');
