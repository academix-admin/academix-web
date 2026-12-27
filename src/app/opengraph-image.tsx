import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { ImageResponse } from 'next/og';

/** The picture a shared Academix link shows when its page draws none of its own (WhatsApp, X, Facebook). Drawn once, at build. */
export const alt = 'Academix: live quizzes on what you know';
export const size = { width: 1200, height: 630 };
export const contentType = 'image/png';
export const dynamic = 'force-static';

const answers: [string, boolean][] = [['Lagos', false], ['Abuja', true], ['Kano', false]];

export default async function Image() {
  const [logo, font] = await Promise.all([readFile(join(process.cwd(), 'public/icon-192.png')), readFile(join(process.cwd(), 'src/app/_share/Almarai-ExtraBold.ttf'))]);
  return new ImageResponse(
    (
      <div style={{ width: '100%', height: '100%', display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '64px 72px', background: 'linear-gradient(135deg, #0b7a3b, #01401d)', color: '#ffffff', fontFamily: 'Almarai' }}>
        <div style={{ display: 'flex', flexDirection: 'column', justifyContent: 'space-between', height: '100%', width: 600 }}>
          <div style={{ display: 'flex', alignItems: 'center', fontSize: 40 }}>
            {/* eslint-disable-next-line @next/next/no-img-element -- next/image does not exist inside a drawn picture */}
            <img src={`data:image/png;base64,${logo.toString('base64')}`} width={72} height={72} style={{ borderRadius: 18, marginRight: 20 }} alt="" />
            Academix
          </div>
          <div style={{ display: 'flex', flexDirection: 'column', fontSize: 88, lineHeight: 1.08, letterSpacing: -3 }}><span>Live quizzes</span><span>on what</span><span>you know.</span></div>
          <div style={{ display: 'flex', fontSize: 32, opacity: 0.9 }}>Try one free. No account needed.</div>
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', width: 410, padding: 32, borderRadius: 36, background: '#ffffff', color: '#10261a' }}>
          <div style={{ display: 'flex', fontSize: 36, lineHeight: 1.2, marginBottom: 24 }}>What is the capital of Nigeria?</div>
          {answers.map(([a, right], i) => (
            <div key={a} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', height: 78, padding: '0 26px', marginTop: i ? 14 : 0, borderRadius: 22, fontSize: 32, background: right ? '#1c6b1e' : '#eef3ef', color: right ? '#ffffff' : '#10261a' }}>
              {a}
              {right ? <svg width="34" height="34" viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="#ffffff" strokeWidth="3.4" strokeLinecap="round" strokeLinejoin="round" /></svg> : null}
            </div>
          ))}
        </div>
      </div>
    ),
    { ...size, fonts: [{ name: 'Almarai', data: font, weight: 800, style: 'normal' }] },
  );
}
