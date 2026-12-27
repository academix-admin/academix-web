import type { Metadata } from 'next';
import { pageMeta } from '@/lib/seo';
import PractiseRound from './PractiseRound';

/** /practise/<topic>: a free practice round anyone can open from a shared link (5.4g item 8). */
type Props = { params: Promise<{ topicId: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  return pageMeta({ title: 'Practise free', description: 'A free practice round: no account, nothing to pay. Can you get them all right?', path: `/practise/${(await params).topicId}` });
}

export default async function Page({ params }: Props) {
  const { topicId } = await params;
  return <PractiseRound topicId={topicId} />;
}
