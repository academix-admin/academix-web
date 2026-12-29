import type { Metadata } from 'next';

/** The picture a link shows when the page has none of its own (src/app/opengraph-image.tsx). */
const PICTURE = { url: '/opengraph-image', width: 1200, height: 630, alt: 'Academix: live quizzes on what you know' };

const cut = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 3).trimEnd()}...` : s);

/**
 * What a search result and a shared link say about a public page: its own title and line, one address (so the same page with
 * `?ref=` or `?req=` counts once) and a large picture. Titles stay under 60 characters and lines under 155, so neither is cut off.
 * `picture`: a drawn one of its own (src/app/card). `link`: the address a preview is about, when it says more than the page's (a score to beat).
 */
export function pageMeta({ title, description, path, shareTitle, picture, link }: { title: string; description: string; path: string; shareTitle?: string; picture?: string; link?: string }): Metadata {
  const shown = cut(shareTitle ?? title, 60), line = cut(description, 155), images = { images: [picture ? { ...PICTURE, url: picture, alt: shown } : PICTURE] };
  return {
    title: { absolute: title.includes('Academix') ? cut(title, 60) : `${cut(title, 49)} | Academix` },
    description: line,
    alternates: { canonical: path },
    openGraph: { type: 'website', siteName: 'Academix', url: link ?? path, title: shown, description: line, ...images },
    twitter: { card: 'summary_large_image', title: shown, description: line, ...images },
  };
}
