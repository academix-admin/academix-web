import { describe, expect, it } from 'vitest';
import { topicScene } from './topic-scene';

describe('a topic\'s picture', () => {
  it.each([
    ['Champions League', 'football'], ['World Cup 2026', 'football'], ['Nigerian History since Independence', 'nigeria'], ['Ekiti State', 'nigeria'],
    ['University Life', 'words'], ['Mathématiques', 'maths'], ['World History', 'world'], ['Biology for WAEC', 'science'], ['Career advice', 'world'],
    ['Afrobeats', 'music'], ['Farm animals', 'nature'], ['Bank and money', 'money'], ['Apple pie', 'world'], ['', 'world'], [null, 'world'],
  ])('%s is %s', (name, scene) => expect(topicScene(name)).toBe(scene));
});
