import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { ImageResponse } from 'next/og';
import { readLook } from '@/lib/pictures/looks';

/**
 * The picture a shared link shows (WhatsApp, X, Facebook, Instagram). One drawing for every kind of link: the thing's own scene in its own
 * colours, what it asks in big type, and one line that says what to do. Never the right answer.
 */
export type Card = { scene: string; kicker: string; title: string; big?: string | null; options?: string[]; foot: string; by?: string | null };
const size = { width: 1200, height: 630 };
const read = (p: string) => readFile(join(process.cwd(), p));
const part = async (key: string) => { const t = await read(`public/scenes/${key}.svg`).then(String).catch(() => ''); return t.slice(t.indexOf('>') + 1, t.lastIndexOf('</svg>')); };

async function scenery(code: string): Promise<string> {
  const look = readLook(code), [top, bottom] = look.colours;
  const [back, subject] = await Promise.all([look.back === null ? '' : part(`back${look.back}`), part(look.part)]);
  const mirror = look.mirror ? ' transform="translate(400 0) scale(-1 1)"' : '';
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1200" height="630" viewBox="0 0 1200 630"><defs>`
    + `<linearGradient id="bg" x2="0" y2="1"><stop stop-color="${top}"/><stop offset="1" stop-color="${bottom}"/></linearGradient>`
    + `<linearGradient id="dim"><stop offset=".3" stop-color="#000" stop-opacity=".5"/><stop offset=".78" stop-color="#000" stop-opacity="0"/></linearGradient>`
    // The scene is a square laid over the right of the picture: its left edge fades, or a hill ends in a straight line.
    + `<linearGradient id="edge" gradientUnits="userSpaceOnUse" x1="712" x2="830" y2="0"><stop stop-color="#000"/><stop offset="1" stop-color="#fff"/></linearGradient><mask id="soft"><rect width="1200" height="630" fill="url(#edge)"/></mask></defs>`
    + `<rect width="1200" height="630" fill="url(#bg)"/><g mask="url(#soft)"><g transform="translate(712 -92) scale(1.28)">${back.replaceAll('@', 'b')}<g${mirror}>${subject.replaceAll('@', 's')}</g></g></g>`
    + `<rect width="1200" height="630" fill="url(#dim)"/></svg>`;
  return `data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}`;
}
const cut = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 1).trimEnd()}…` : s);
const sizeOf = (n: number, small: boolean) => (small ? (n > 90 ? 42 : n > 55 ? 48 : 56) : n > 70 ? 56 : n > 36 ? 68 : 84);

export async function drawCard(c: Card): Promise<ImageResponse> {
  const [logo, font, more, pic] = await Promise.all([read('public/icon-192.png'), read('src/app/_share/Almarai-ExtraBold.ttf'), read('src/app/_share/noto-sans-latin-ext-800-normal.woff'), scenery(c.scene)]);
  const bright = readLook(c.scene).colours[2], title = cut(c.title, 130), options = (c.options ?? []).slice(0, 4).map((o) => cut(o, 34)), pairs = options.length > 2 && options.every((o) => o.length <= 17);
  return new ImageResponse(
    (
      <div style={{ width: '100%', height: '100%', display: 'flex', position: 'relative', color: '#ffffff', fontFamily: 'Almarai, Noto' }}>
        {/* eslint-disable-next-line @next/next/no-img-element -- next/image does not exist inside a drawn picture */}
        <img src={pic} width={1200} height={630} style={{ position: 'absolute', top: 0, left: 0 }} alt="" />
        <div style={{ display: 'flex', flexDirection: 'column', justifyContent: 'space-between', width: 760, height: 630, padding: '48px 0 48px 60px' }}>
          <div style={{ display: 'flex', alignItems: 'center', fontSize: 34 }}>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`data:image/png;base64,${logo.toString('base64')}`} width={60} height={60} style={{ borderRadius: 16, marginRight: 18 }} alt="" />
            Academix
            <div style={{ display: 'flex', marginLeft: 22, padding: '10px 20px', borderRadius: 999, background: bright, color: '#10261a', fontSize: 26 }}>{cut(c.kicker, 30)}</div>
          </div>
          <div style={{ display: 'flex', flexDirection: 'column' }}>
            {c.big ? <div style={{ display: 'flex', fontSize: 150, lineHeight: 1, letterSpacing: -6, color: bright, marginBottom: 14 }}>{c.big}</div> : null}
            <div style={{ display: 'flex', fontSize: sizeOf(title.length, options.length > 0 || Boolean(c.big)), lineHeight: 1.14, letterSpacing: -1 }}>{title}</div>
            {options.length ? (
              <div style={{ display: 'flex', flexWrap: 'wrap', marginTop: 24, width: 700 }}>
                {options.map((o) => (
                  <div key={o} style={{ display: 'flex', alignItems: 'center', width: pairs ? 336 : 686, height: options.length > 2 && !pairs ? 54 : 64, marginRight: 14, marginBottom: 12, padding: '0 24px', borderRadius: 20, background: 'rgba(255,255,255,.94)', color: '#10261a', fontSize: 28 }}>{o}</div>
                ))}
              </div>
            ) : null}
          </div>
          <div style={{ display: 'flex', alignItems: 'center', fontSize: 28 }}>
            <div style={{ display: 'flex', padding: '12px 24px', borderRadius: 999, background: '#ffffff', color: '#10261a' }}>{c.foot}</div>
            {c.by ? <div style={{ display: 'flex', marginLeft: 20, opacity: 0.92 }}>{cut(c.by, 34)}</div> : null}
          </div>
        </div>
      </div>
    ),
    { ...size, fonts: [{ name: 'Almarai', data: font, weight: 800, style: 'normal' }, { name: 'Noto', data: more, weight: 800, style: 'normal' }], headers: { 'Cache-Control': 'public, max-age=3600, s-maxage=3600, stale-while-revalidate=604800' } },
  );
}
