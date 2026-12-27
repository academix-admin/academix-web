import { pageMeta } from '@/lib/seo';
import { readPublicFeed } from '@/lib/feed/public-feed';
import VisitorFeed from './visitor-feed';

/** /play: the quiz feed for anyone, no account (ACADEMIX_PLAN Part XI). Built once a minute and served from the edge. */
export const revalidate = 60;
export const metadata = pageMeta({ title: 'Play quizzes free', description: 'Swipe, answer, beat your friends. No account needed.', path: '/play' });

export default async function Page() {
  const [en, fr] = await Promise.all([readPublicFeed('en', 0), readPublicFeed('fr', 0)]);
  return <VisitorFeed first={{ en, fr }} place="play" />;
}
