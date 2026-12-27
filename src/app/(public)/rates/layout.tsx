import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'Coin rates', description: 'What an Academix coin costs and is worth in your currency today, with the fees shown.', path: '/rates' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
