import { describe, expect, it } from 'vitest';
import { jobsFor, kindOf, writesQuestions } from './contribute-kinds';

const all = { writes: true, checks: true }, writer = { writes: true, checks: false };
describe('Contribute fits the role', () => {
  it('puts each kind\'s own work first', () => {
    const first = (r: string, may = writer) => jobsFor(`Roles.${r}`, may)[0];
    expect(['creator', 'academix_creator', 'manager', 'administrator'].map((r) => first(r))).toEqual(['write', 'write', 'write', 'write']);
    expect(['reviewer', 'academix_reviewer'].map((r) => first(r, all))).toEqual(['check', 'check']);
    expect(['translator', 'teacher', 'parent', 'celebrity', 'organization', 'academic_institution'].map((r) => first(r))).toEqual(['translate', 'classes', 'family', 'post', 'team', 'classes']);
  });
  it('never offers what the server says a role may not do', () => {
    expect(jobsFor('Roles.reviewer', writer)).toEqual(['write', 'post']);
    expect(jobsFor('Roles.creator', writer)).not.toContain('check');
    expect([jobsFor('Roles.reviewer', all).includes('translations'), jobsFor('Roles.reviewer', { ...all, translations: 2 })[1], jobsFor('Roles.creator', { ...writer, translations: 2 }).includes('translations')]).toEqual([false, 'translations', false]);
    expect(jobsFor('Roles.teacher', { writes: false, checks: false })).toEqual(['classes', 'post']);
  });
  it('a translator translates and a parent keeps to the family: neither writes for the bank', () => {
    expect([writesQuestions('Roles.translator', true), writesQuestions('Roles.parent', true), writesQuestions('Roles.teacher', true)]).toEqual([false, false, true]);
  });
  it('a role it has never heard of gets the writer\'s page', () => expect(kindOf('Roles.something_new')).toBe('writer'));
});
