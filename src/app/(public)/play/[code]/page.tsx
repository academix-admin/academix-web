import type { Metadata } from 'next';
import { pageMeta } from '@/lib/seo';
import { readQuestion, readScore, withQuestion, withScore } from '@/lib/share/score';
import SharePlay from './SharePlay';
import VisitorFeed from '../visitor-feed';
import { readPublicFeed, readPublicQuiz } from '@/lib/feed/public-feed';
import { readQuiz, readSharedQuiz } from './read-quiz';

/**
 * /play/<code>: one quiz, with an address of its own (ACADEMIX_PLAN Part VIII §10; owner, 29 Dec 2026: "/play/{id}"). The page itself is the
 * client component; this server part names it and its link preview, so a link on WhatsApp or X shows the question, or the score to beat (`?s=4-5`).
 * `?q=`: the question they were looking at. The page opens on it, ready to answer, with the feed after it.
 */
type Props = { params: Promise<{ code: string }>; searchParams: Promise<{ s?: string | string[]; q?: string | string[]; go?: string | string[] }> };

export async function generateMetadata({ params, searchParams }: Props): Promise<Metadata> {
  const code = (await params).code.toLowerCase(), ask = await searchParams, score = readScore(ask.s), at = score ? null : readQuestion(ask.q);
  const [q, sent] = await Promise.all([readQuiz(code), at ? readPublicQuiz(code, 'en', at) : null]);
  if (!q) return { title: 'Quiz', robots: { index: false } };
  const shareTitle = score ? `I got ${score.n}/${score.total} in ${q.title}. Beat me?` : (at && sent?.card.question.id.startsWith(at) ? sent.card.question.body : q.title);
  const description = score ? 'Same questions, same clock. Free, and no account needed.'
    : q.owner && q.owner !== 'Academix' ? `A quiz by ${q.owner} on Academix. Free, and no account needed.` : 'Can you get them all? Free, and no account needed.';
  return pageMeta({ title: q.title, shareTitle, description, path: `/play/${code}`, link: withQuestion(withScore(`/play/${code}`, score), at), picture: withQuestion(withScore(`/card/quiz/${code}`, score), at) });
}

export default async function Page({ params, searchParams }: Props) {
  const code = (await params).code.toLowerCase(), ask = await searchParams, at = ask.go || readScore(ask.s) ? null : readQuestion(ask.q);
  const [quiz, dressed, en, fr] = await Promise.all([readSharedQuiz(code), readPublicQuiz(code, 'en', at), readPublicFeed('en', 0), readPublicFeed('fr', 0)]);
  const card = at && dressed?.card.question.id.startsWith(at) ? dressed.card : null;
  if (card) {
    const after = (f: typeof en) => ({ cards: [card, ...(f?.cards ?? []).filter((c) => c.question.id !== card.question.id)], more: f?.more ?? true });
    return <VisitorFeed first={{ en: after(en), fr: after(fr) }} place={`${code}:${at}`} sent={card.question.id} />;
  }
  return <SharePlay code={code} read={quiz} dressed={dressed} first={{ en, fr }} />;
}
