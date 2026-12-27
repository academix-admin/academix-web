import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Help', description: 'Answers about playing, coins, withdrawals and your account on Academix.', path: '/help' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
