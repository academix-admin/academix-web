import type { Metadata } from 'next';
import SharePlay from './SharePlay';
import { readQuiz } from './read-quiz';

/**
 * /q/<code>: a shared quiz about someone (ACADEMIX_PLAN Part VIII §10). The page itself is the client
 * component; this server part names the page and its link preview (title, and the card drawn by
 * opengraph-image.tsx), so a link posted on WhatsApp or X shows the quiz, not a bare URL.
 */
type Props = { params: Promise<{ code: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { code } = await params;
  const q = await readQuiz(code);
  if (!q) return { title: 'Academix quiz' };
  const description = q.owner
    ? `A quiz about ${q.owner} on Academix. ${q.plays} played so far. Can you top the board?`
    : 'A quiz on Academix.';
  return {
    title: `${q.title} | Academix`,
    description,
    openGraph: { title: q.title, description, type: 'website' },
    twitter: { card: 'summary_large_image', title: q.title, description },
  };
}

export default async function Page({ params }: Props) {
  const { code } = await params;
  return <SharePlay code={code.toLowerCase()} />;
}
