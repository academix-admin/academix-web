import { describe, expect, it } from 'vitest';
import en from '@/i18n/en.json';
import fr from '@/i18n/fr.json';
import { roleName } from '@/utils/roleLadder';
import { groupsFor, tilesFor } from './places';

const all = (feed: boolean, administrator: boolean) => [...tilesFor({ feed }), ...groupsFor({ feed, administrator }).flatMap((g) => g.places)];
const say = (words: Record<string, string>) => (key: string) => words[key] ?? key;

describe('places on Profile', () => {
  it('lists a page once, and no two neighbours share an icon', () => {
    const pages = all(true, true).map((p) => p.page);
    expect(new Set(pages).size).toBe(pages.length);
    for (const g of groupsFor({ feed: true, administrator: true })) expect(new Set(g.places.map((p) => p.icon)).size).toBe(g.places.length);
  });
  it('shows the team group to administrators only', () => {
    expect(groupsFor({ feed: true, administrator: false }).map((g) => g.id)).toEqual(['account', 'how', 'help']);
    expect(groupsFor({ feed: true, administrator: true }).map((g) => g.id)).toEqual(['account', 'team', 'how', 'help']);
    // An agent of the help centre: the desk and nothing else of the team's.
    expect(groupsFor({ feed: true, administrator: false, agent: true }).find((g) => g.id === 'team')?.places.map((p) => p.page)).toEqual(['help_desk']);
  });
  it('leaves out what needs the feed where there is none', () => {
    expect(all(false, true).map((p) => p.page).filter((p) => /feed|verif/.test(p))).toEqual([]);
  });
  it('has every word in both languages', () => {
    const keys = [...all(true, true).flatMap((p) => [p.label, p.note ?? p.label]), ...groupsFor({ feed: true, administrator: true }).map((g) => g.title)];
    for (const words of [en, fr] as Record<string, string>[]) expect(keys.filter((k) => !words[k])).toEqual([]);
  });
});

describe('role names', () => {
  it('names a translator, in the language asked for', () => {
    expect(roleName('Roles.translator', say(en), 'en')).toBe('Translator');
    expect(roleName('Roles.translator', say(fr), 'fr')).toBe('Traducteur');
  });
  it('names a role made later from its own code', () => {
    expect(roleName('Roles.game_master', say(en), 'en')).toBe('Game master');
    expect(roleName(null, say(en), 'en')).toBe('');
  });
});
