import type { Metadata } from 'next';

/** The picture a link shows when the page has none of its own (src/app/opengraph-image.tsx). */
const PICTURE = { url: '/opengraph-image', width: 1200, height: 630, alt: 'Academix: live quizzes on what you know' };

const cut = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 3).trimEnd()}...` : s);

/**
 * What a search result and a shared link say about a public page: its own title and line, one address (so the same page with
 * `?ref=` or `?req=` counts once) and a large picture. Titles stay under 60 characters and lines under 155, so neither is cut off.
 * `ownPicture`: the page's folder draws its own with opengraph-image.tsx.
 */
export function pageMeta({ title, description, path, shareTitle, ownPicture = false }: { title: string; description: string; path: string; shareTitle?: string; ownPicture?: boolean }): Metadata {
  const shown = cut(shareTitle ?? title, 60), line = cut(description, 155), images = ownPicture ? {} : { images: [PICTURE] };
  return {
    title: { absolute: title.includes('Academix') ? cut(title, 60) : `${cut(title, 49)} | Academix` },
    description: line,
    alternates: { canonical: path },
    openGraph: { type: 'website', siteName: 'Academix', url: path, title: shown, description: line, ...images },
    twitter: { card: 'summary_large_image', title: shown, description: line, ...images },
  };
}
