import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Terms of service', description: 'The agreement between you and Academix: accounts, coins, paid games, fair play and your own questions.', path: '/terms' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
