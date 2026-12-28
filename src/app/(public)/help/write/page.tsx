import { Suspense } from 'react';
import { helpOnServer } from '@/lib/help/help-server';
import { pageMeta } from '@/lib/seo';
import HelpPublicPage from '../HelpPublicPage';

export const metadata = pageMeta({ title: 'Write to us', description: 'Tell Academix about a problem, a payment, a question or an idea.', path: '/help/write' });

export default async function Page() { return <Suspense><HelpPublicPage first={await helpOnServer()} write /></Suspense>; }
