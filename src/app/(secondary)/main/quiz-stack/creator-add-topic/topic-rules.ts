/** What a new topic or category needs, and who may see it. The app's twin is `topic_rules.dart`. */
export type Control = { control_key: string; control_value: boolean };
export type Audience = { age: Control[]; country: Control[]; language: Control[]; gender: Control[] };
export type TopicDraft = {
  at: number; name: string; image: string; minAge: number; myCountry: boolean;
  /** It is in, but its picture did not save yet. */
  unsaved: string | null;
};
export const EMPTY_TOPIC: TopicDraft = { at: 0, name: '', image: '', minAge: 0, myCountry: false, unsaved: null };
export const AGES = [0, 13, 16, 18];
export const NAME_MAX = 60;
export const tidy = (name: string) => name.trim().replace(/\s+/g, ' ');

/** What is missing in the name, as a string key; null when it is ready. */
export function nameProblem(name: string): string | null {
  return tidy(name).length < 2 || !/\p{L}/u.test(name) ? 'nt_need_name' : null;
}

/** "Only my country" is offered only where it works: we know the country, and the parent is open there. */
export const canNarrow = (parent: Audience | null, myIso: string | null) => !!myIso && !!parent?.country.some((c) => c.control_value && c.control_key === myIso.toLowerCase());
type Sent = { id: string; value: boolean };
/** The audience as the content service takes it. It starts from the parent's and is only ever narrowed. */
export function audience(parent: Audience, d: Pick<TopicDraft, 'minAge' | 'myCountry'>, myIso: string | null) {
  const as = (cs: Control[], keep: (key: string) => boolean = () => true): Sent[] => cs.map((c) => ({ id: c.control_key, value: !!c.control_value && keep(c.control_key) }));
  const mine = myIso?.toLowerCase() ?? null;
  return {
    ageControl: as(parent.age, (k) => Number(k) >= d.minAge), genderControl: as(parent.gender), languageControl: as(parent.language),
    countryControl: as(parent.country, (k) => !d.myCountry || !mine || k === mine),
  };
}
/** The checker's reasons (R0 to R5), each once; R0 when it gave none this page knows. */
export function reasons(violated: unknown): string[] {
  const known = [...new Set((Array.isArray(violated) ? violated : []).map(String).filter((c) => /^R[0-5]$/.test(c)))];
  return known.length ? known : ['R0'];
}
