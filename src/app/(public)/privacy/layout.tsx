import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Privacy policy', description: 'What Academix keeps about you, why, who helps us run it, and how to see, correct or delete it.', path: '/privacy' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
