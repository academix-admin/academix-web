import { Suspense } from 'react';
import { helpOnServer } from '@/lib/help/help-server';
import HelpPublicPage from './HelpPublicPage';

export const revalidate = 60;

/** The questions as search engines read them, beside the page itself. */
export default async function Page() {
  const first = await helpOnServer();
  const faq = first?.articles.length ? { '@context': 'https://schema.org', '@type': 'FAQPage', mainEntity: first.articles.map((a) => ({ '@type': 'Question', name: a.title, acceptedAnswer: { '@type': 'Answer', text: a.body } })) } : null;
  return (
    <>
      {faq && <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(faq).replace(/</g, '\\u003c') }} />}
      <Suspense><HelpPublicPage first={first} /></Suspense>
    </>
  );
}
