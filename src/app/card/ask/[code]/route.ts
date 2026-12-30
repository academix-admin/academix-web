import { NextResponse, type NextRequest } from 'next/server';
import sharp from 'sharp';
import { drawPost } from '@/app/_share/draw';
import { readPublicQuiz } from '@/lib/feed/public-feed';
import { readQuestion } from '@/lib/share/score';

/**
 * /card/ask/<code>?q=<the question>: one question of the feed as a picture to post (management puts it on our Instagram on a day with no reel).
 * A JPEG, because Instagram takes nothing else. A question we can't read is a 404: posting some other picture would be worse than posting none.
 */
export const runtime = 'nodejs';

export async function GET(req: NextRequest, { params }: { params: Promise<{ code: string }> }) {
  const code = (await params).code.toLowerCase(), at = readQuestion(req.nextUrl.searchParams.get('q')), card = at && (await readPublicQuiz(code, 'en', at))?.card;
  if (!card || !card.maker.official || !card.question.id.startsWith(at)) return new NextResponse(null, { status: 404, headers: { 'Cache-Control': 'no-store' } });
  const png = await drawPost({ scene: card.scene, kicker: card.topic_name, title: card.question.body, options: card.question.options.map((o) => o.body), code });
  const jpeg = await sharp(Buffer.from(png)).jpeg({ quality: 90 }).toBuffer();
  return new NextResponse(new Uint8Array(jpeg), { headers: { 'Content-Type': 'image/jpeg', 'Cache-Control': 'public, max-age=3600, s-maxage=86400' } });
}
