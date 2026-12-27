import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Rewards', description: 'Daily streaks, levels, missions and achievements on Academix, and what each one gives you.', path: '/rewards' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
