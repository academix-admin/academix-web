import { notFound } from 'next/navigation';
import { pageMeta } from '@/lib/seo';
import { GAMES, gameOf } from '@/lib/games/game-rules';
import { readScore } from '@/lib/share/score';
import GamePlay from '../GamePlay';

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ s?: string; q?: string }> };
export const generateStaticParams = () => GAMES.map((g) => ({ id: g.id }));

/** `?s=4-8`: the sender's score, so the preview is a dare. `?q=sudan`: the question a reel showed comes first. */
export async function generateMetadata({ params, searchParams }: Props) {
  const g = gameOf((await params).id), score = readScore((await searchParams).s);
  if (!g) return {};
  return pageMeta({ title: g.title.en, description: `${g.line.en} Free, no account needed.`, path: `/games/${g.id}`,
    ...(score ? { shareTitle: `I got ${score.n} of ${score.total}. Can you beat me?`, picture: `/card/game/${g.id}?s=${score.n}-${score.total}`, link: `/games/${g.id}?s=${score.n}-${score.total}` } : { shareTitle: g.line.en, picture: `/card/game/${g.id}` }) });
}
export default async function Page({ params, searchParams }: Props) {
  const g = gameOf((await params).id), { s, q } = await searchParams;
  if (!g) notFound();
  return <GamePlay key={g.id} game={g} first={g.rounds.some((r) => r.id === q) ? q : undefined} beat={readScore(s) ?? undefined} />;
}
