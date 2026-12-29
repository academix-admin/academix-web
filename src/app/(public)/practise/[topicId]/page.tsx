import type { Metadata } from 'next';
import { pageMeta } from '@/lib/seo';
import { readScore, withScore } from '@/lib/share/score';
import { readTopic } from '../read-topic';
import PractiseRound from './PractiseRound';

/** /practise/<topic>: a free practice round anyone can open from a shared link (5.4g item 8). `?s=4-5`: the score to beat. */
type Props = { params: Promise<{ topicId: string }>; searchParams: Promise<{ s?: string | string[] }> };

export async function generateMetadata({ params, searchParams }: Props): Promise<Metadata> {
  const { topicId } = await params, score = readScore((await searchParams).s), t = await readTopic(topicId), path = `/practise/${topicId}`;
  if (!t) return pageMeta({ title: 'Practise free', description: 'A free practice round: no account, nothing to pay. Can you get them all right?', path });
  return pageMeta({
    title: `Practise ${t.name}`, shareTitle: score ? `I got ${score.n}/${score.total} in ${t.name}. Beat me?` : `${t.name}: how many can you get?`,
    description: `Free ${t.name} questions, with why each answer is right. No account needed.`, path, link: withScore(path, score), picture: withScore(`/card/topic/${topicId}`, score),
  });
}

export default async function Page({ params }: Props) {
  const { topicId } = await params, [en, fr] = await Promise.all([readTopic(topicId), readTopic(topicId, 'fr')]);
  return <PractiseRound topicId={topicId} names={{ en: en?.name ?? null, fr: fr?.name ?? null }} />;
}
