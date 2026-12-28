import { pageMeta } from '@/lib/seo';
import { getSiteUrl } from '@/lib/site-url';
import { openOnServer } from '@/lib/open/open-server';
import LandingPage from './LandingPage';

export const metadata = pageMeta({ title: 'Academix: live quizzes on what you know', description: 'Play live quizzes against real people, practise free, and make quizzes your friends can answer. Try one now, no account needed.', path: '/' });

/** Who runs the site, in the form search engines read. */
const about = () => {
  const url = getSiteUrl(), id = `${url}/#organization`;
  return {
    '@context': 'https://schema.org',
    '@graph': [
      { '@type': 'Organization', '@id': id, name: 'Academix', legalName: 'Jimstech Innovations Nigeria Limited', url, logo: `${url}/icon-512.png`, sameAs: ['https://www.instagram.com/academix4u'] },
      { '@type': 'WebSite', '@id': `${url}/#website`, name: 'Academix', alternateName: ['Academix4u', 'academix4u.com'], url, inLanguage: ['en', 'fr'], publisher: { '@id': id } },
    ],
  };
};

export default async function Page() {
  const open = await openOnServer();
  return (
    <>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(about()).replace(/</g, '\\u003c') }} />
      <LandingPage open={open} />
    </>
  );
}
