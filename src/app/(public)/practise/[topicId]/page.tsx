import type { Metadata } from 'next';
import PractiseRound from './PractiseRound';

/** /practise/<topic>: a free practice round anyone can open from a shared link (5.4g item 8). */
type Props = { params: Promise<{ topicId: string }> };

export const metadata: Metadata = {
  title: 'Practise free | Academix',
  description: 'A free practice round on Academix: no account, nothing to pay. Can you get them all right?',
  openGraph: { title: 'Practise free on Academix', description: 'No account, nothing to pay. Can you get them all right?', type: 'website' },
};

export default async function Page({ params }: Props) {
  const { topicId } = await params;
  return <PractiseRound topicId={topicId} />;
}
