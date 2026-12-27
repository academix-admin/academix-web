import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'How a game is shared out', description: 'Where each entry goes: the winners, the players who come close, and the people who made and checked the questions.', path: '/payout' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
