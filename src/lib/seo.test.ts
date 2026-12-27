import { describe, expect, it } from 'vitest';
import { pageMeta } from './seo';

describe('pageMeta', () => {
  it('names the site once, gives one address and a picture', () => {
    const m = pageMeta({ title: 'Help', description: 'Answers.', path: '/help' });
    expect(m.title).toEqual({ absolute: 'Help | Academix' });
    expect(pageMeta({ title: 'About Academix', description: '', path: '/about' }).title).toEqual({ absolute: 'About Academix' });
    expect(m.alternates?.canonical).toBe('/help');
    expect(m.openGraph?.images).toEqual([{ url: '/opengraph-image', width: 1200, height: 630, alt: 'Academix: live quizzes on what you know' }]);
  });
  it('cuts what a search result would cut, and leaves a page its own picture', () => {
    const m = pageMeta({ title: 'x'.repeat(80), description: 'y'.repeat(200), path: '/q/a', ownPicture: true });
    expect((m.title as { absolute: string }).absolute.length).toBeLessThanOrEqual(60);
    expect(m.description).toHaveLength(155);
    expect(m.openGraph).not.toHaveProperty('images');
  });
});
