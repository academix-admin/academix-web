import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'How to play', description: 'How a quiz on Academix works, from joining to the result, in a few short steps.', path: '/instructions' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
