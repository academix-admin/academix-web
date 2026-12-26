import type { Metadata } from 'next';
import { readPublicFeed } from '@/lib/feed/public-feed';
import VisitorFeed from './visitor-feed';

/** /play: the quiz feed for anyone, no account (ACADEMIX_PLAN Part XI). Built once a minute and served from the edge. */
export const revalidate = 60;
const title = 'Play quizzes free | Academix', description = 'Swipe, answer, beat your friends. No account needed.';
export const metadata: Metadata = { title, description, openGraph: { title, description, type: 'website' }, twitter: { card: 'summary_large_image', title, description } };

export default async function Page() {
  const [en, fr] = await Promise.all([readPublicFeed('en', 0), readPublicFeed('fr', 0)]);
  return <VisitorFeed first={{ en, fr }} place="play" />;
}
