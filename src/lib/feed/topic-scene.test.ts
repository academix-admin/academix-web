import { describe, expect, it } from 'vitest';
import { familyOf } from '@/lib/pictures/looks';

describe('a topic\'s picture', () => {
  it.each([
    ['Champions League', 'football'], ['World Cup 2026', 'football'], ['Nigerian History since Independence', 'nigeria'], ['Ekiti State', 'nigeria'],
    ['University Life', 'words'], ['Mathématiques', 'maths'], ['World History', 'world'], ['Biology for WAEC', 'science'], ['Career advice', 'world'],
    ['Marine & Aquatic Life', 'nature'], ['American History', 'world'], ['History Of Aviation', 'tech'], ['Bible Study', 'words'], ['Electric Current', 'science'], ['Board Games', 'football'], ['Afrobeats', 'music'], ['Farm animals', 'nature'], ['Bank and money', 'money'], ['Apple pie', 'world'], ['', 'world'], [null, 'world'],
  ])('%s is %s', (name, scene) => expect(familyOf(name)).toBe(scene));
});
