import { ImageResponse } from 'next/og';
import { readQuiz } from './read-quiz';

/**
 * The share card for a quiz link (WhatsApp, X, Instagram previews): the question in big type on the
 * Academix green, whose quiz it is, and how many have played. Drawn on the server from share_get_quiz
 * and cached a minute, so yesterday's status shows today's play count.
 */
export const alt = 'A quiz on Academix';
export const size = { width: 1200, height: 630 };
export const contentType = 'image/png';
export const revalidate = 60;

export default async function Image({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const q = await readQuiz(code);
  const title = q?.title ?? 'A quiz on Academix';
  return new ImageResponse(
    (
      <div
        style={{
          width: '100%', height: '100%', display: 'flex', flexDirection: 'column', justifyContent: 'space-between',
          padding: 72, background: 'linear-gradient(160deg, #015c2a, #1d3d1e)', color: '#ffffff', fontFamily: 'sans-serif',
        }}
      >
        <div style={{ display: 'flex', fontSize: 34, fontWeight: 700, opacity: 0.9 }}>Academix</div>
        <div style={{ display: 'flex', fontSize: title.length > 40 ? 72 : 88, fontWeight: 800, lineHeight: 1.05, letterSpacing: -2 }}>
          {title}
        </div>
        <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 34 }}>
          <span>{q?.owner ? `By ${q.owner}` : ''}</span>
          <span>{q ? `${q.plays} played. Your turn.` : 'Play now'}</span>
        </div>
      </div>
    ),
    size,
  );
}
