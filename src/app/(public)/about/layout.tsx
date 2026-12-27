import { pageMeta } from '@/lib/seo';

/** The page is a client component, so its title and link preview live here. */
export const metadata = pageMeta({ title: 'About Academix', description: 'Academix is a live quiz platform where questions are written, checked and translated by people who earn from their work.', path: '/about' });

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
