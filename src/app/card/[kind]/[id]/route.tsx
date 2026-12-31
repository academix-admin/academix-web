import { NextResponse, type NextRequest } from 'next/server';
import { drawCard, type Card } from '@/app/_share/draw';
import { readPublicQuiz } from '@/lib/feed/public-feed';
import { topicLook } from '@/lib/pictures/looks';
import { readQuestion, readScore } from '@/lib/share/score';
import { readQuiz } from '@/app/(public)/play/[code]/read-quiz';
import { readTopic } from '@/app/(public)/practise/read-topic';
import { readTonight } from '@/app/(public)/tonight/read-tonight';
import { gameOf } from '@/lib/games/game-rules';
import { endingOf, endingsOf, storyOf } from '@/lib/story/story-rules';

/**
 * /card/story/<id> (`?e=` the ending they reached), /card/game/<id>, /card/quiz/<code>, /card/topic/<id>, /card/tonight/<who sent it, or ->: the picture a shared link shows. `?s=4-5` makes it a dare, `?q=` shows that question.
 * Anything we can't read shows the site's own picture, never a broken one.
 */
export const runtime = 'nodejs';
type Ctx = { params: Promise<{ kind: string; id: string }> };

async function read(kind: string, id: string, req: NextRequest): Promise<Card | null> {
  const score = readScore(req.nextUrl.searchParams.get('s')), big = score && `${score.n}/${score.total}`;
  if (kind === 'quiz') {
    const code = id.toLowerCase(), [q, inFeed] = await Promise.all([readQuiz(code), readPublicQuiz(code, 'en', readQuestion(req.nextUrl.searchParams.get('q')))]);
    if (!q) return null;
    const at = readQuestion(req.nextUrl.searchParams.get('q')), found = inFeed?.card, c = at && !found?.question.id.startsWith(at) ? undefined : found, scene = found?.scene ?? topicLook(q.title), by = c ? (c.maker.official ? null : `By ${c.maker.name}`) : q.owner ? `By ${q.owner}` : null, kicker = found?.topic_name ?? 'Quiz';
    if (big) return { scene, kicker, big, title: `in ${q.title}. Can you beat it?`, foot: 'Beat this score', by };
    return c ? { scene, kicker, title: c.question.body, options: c.question.options.map((o) => o.body), foot: 'Tap to answer', by: by ?? `${c.questions} questions` }
      : { scene, kicker, title: q.title, foot: 'Play free', by };
  }
  if (kind === 'topic') {
    const t = await readTopic(id);
    if (!t) return null;
    const scene = topicLook(t.name);
    return big ? { scene, kicker: 'Practice', big, title: `in ${t.name}. Can you beat it?`, foot: 'Beat this score', by: 'Free, no account' }
      : { scene, kicker: 'Practise free', title: t.name, foot: 'Try a round', by: `${t.questions} questions, no account` };
  }
  if (kind === 'tonight') {
    const g = await readTonight('en', id === '-' ? null : id);
    if (!g?.topic) return null;
    return { scene: topicLook(g.topic), kicker: "Tonight's game", title: g.from ? `${g.from.name} is playing ${g.topic}` : g.topic, foot: 'Join in', by: '8pm, every evening' };
  }
  if (kind === 'game') {
    const g = gameOf(id);
    if (!g) return null;
    const art = { scene: 'world', story: { cover: g.at, people: [g.glad] }, by: 'Free, no account' };
    return big ? { ...art, kicker: g.title.en, big, title: 'Can you beat me?', foot: 'Beat this score' } : { ...art, kicker: g.title.en, title: g.line.en, foot: 'Play now' };
  }
  if (kind === 'story') {
    const s = storyOf(id), end = endingOf(s, req.nextUrl.searchParams.get('e'));
    if (!s) return null;
    return { scene: 'world', story: { cover: s.cover, people: s.people }, kicker: 'You choose', title: end ? `I ended as “${end.en}”. What will you get?` : s.line.en, foot: end ? 'Find your ending' : 'What do you do?', by: `${endingsOf(s).length} endings` };
  }
  return null;
}

export async function GET(req: NextRequest, { params }: Ctx) {
  const { kind, id } = await params;
  const card = await read(kind, id, req).catch(() => null);
  if (card) {
    try {
      const drawn = await drawCard(card), body = await drawn.arrayBuffer();
      return new NextResponse(body, { headers: drawn.headers });
    } catch { /* the site's own picture, below */ }
  }
  // Not kept: the next asker may find it readable again.
  return NextResponse.redirect(new URL('/opengraph-image', req.nextUrl.origin), { status: 307, headers: { 'Cache-Control': 'no-store' } });
}
