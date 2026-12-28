import type { Metadata } from 'next';
import { Suspense } from 'react';
import { helpOnServer } from '@/lib/help/help-server';
import { pageMeta } from '@/lib/seo';
import HelpPublicPage from '../HelpPublicPage';

export const revalidate = 60;
type Props = { params: Promise<{ slug: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { slug } = await params, a = (await helpOnServer())?.articles.find((x) => x.slug === slug);
  return pageMeta({ title: a?.title ?? 'Help', description: a ? a.body.replace(/\s+/g, ' ').slice(0, 155) : 'Answers about playing on Academix.', path: `/help/${slug}` });
}
export default async function Page({ params }: Props) {
  const { slug } = await params;
  return <Suspense><HelpPublicPage first={await helpOnServer()} slug={slug} /></Suspense>;
}
