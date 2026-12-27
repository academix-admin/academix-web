import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Rules of play', description: 'The rules for games on Academix: answering, scoring, fair play and what ends a game.', path: '/rules' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
