import { describe, expect, it } from 'vitest';
import { audience, canNarrow, nameProblem, reasons, tidy, type Audience } from './topic-rules';

const on = (...keys: string[]) => keys.map((k) => ({ control_key: k, control_value: true }));
const parent: Audience = { age: [...on('12', '16', '30'), { control_key: '40', control_value: false }], country: on('ng', 'gh'), language: on('en'), gender: on('m', 'f') };
const open = (cs: { id: string; value: boolean }[]) => cs.filter((c) => c.value).map((c) => c.id);

describe('a new topic', () => {
  it('needs a real name', () => {
    expect(nameProblem('  ')).toBe('nt_need_name');
    expect(nameProblem('12')).toBe('nt_need_name');
    expect(nameProblem('Été')).toBeNull();
    expect(tidy('  World   War ')).toBe('World War');
  });
  it('is for everyone its category is for, unless narrowed', () => {
    const all = audience(parent, { minAge: 0, myCountry: false }, 'NG');
    expect(open(all.ageControl)).toEqual(['12', '16', '30']);
    expect(open(all.countryControl)).toEqual(['ng', 'gh']);
    const few = audience(parent, { minAge: 16, myCountry: true }, 'NG');
    expect(open(few.ageControl)).toEqual(['16', '30']);
    expect(open(few.countryControl)).toEqual(['ng']);
    expect(open(few.genderControl)).toEqual(['m', 'f']);
  });
  it('never shuts everyone out when the country is not known', () => {
    expect(open(audience(parent, { minAge: 0, myCountry: true }, null).countryControl)).toEqual(['ng', 'gh']);
  });
  it('offers only my country where it works', () => {
    expect([canNarrow(parent, 'NG'), canNarrow(parent, 'FR'), canNarrow(parent, null), canNarrow(null, 'NG')]).toEqual([true, false, false, false]);
  });
  it('says each reason once', () => {
    expect(reasons(['R5', 'R5', 'X'])).toEqual(['R5']);
    expect(reasons(null)).toEqual(['R0']);
  });
});
