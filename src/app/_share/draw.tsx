import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { ImageResponse } from 'next/og';
import { readLook } from '@/lib/pictures/looks';

/**
 * The picture a shared link shows (WhatsApp, X, Facebook, Instagram). One drawing for every kind of link: the thing's own scene in its own
 * colours, what it asks in big type, and one line that says what to do. Never the right answer.
 */
export type Card = { scene: string; kicker: string; title: string; big?: string | null; options?: string[]; foot: string; by?: string | null; story?: { cover: string; people: string[] } };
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
/** A story's own place and people, on the right. */
async function place({ cover, people }: { cover: string; people: string[] }): Promise<string> {
  const inside = async (name: string) => { const t = await read(`public/story/${name}.svg`).then(String).catch(() => ''); return t.slice(t.indexOf('>') + 1, t.lastIndexOf('</svg>')); };
  const [at, ...who] = await Promise.all([cover, ...people].map(inside));
  // The place starts where the words end, and comes out of the dark: a straight edge would show.
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630"><defs><linearGradient id="in" gradientUnits="userSpaceOnUse" x1="570" x2="760" y2="0"><stop stop-color="#000"/><stop offset="1" stop-color="#fff"/></linearGradient><mask id="soft"><rect width="1200" height="630" fill="url(#in)"/></mask></defs>`
    + `<rect width="1200" height="630" fill="#07140d"/><g mask="url(#soft)"><g transform="translate(560 -270) scale(.7)">${at}</g></g>`
    + who.map((w, i) => `<g transform="translate(${i ? 1230 : 700} 100) scale(${i ? -0.68 : 0.68} .68)">${w}</g>`).join('') + '</svg>';
  return `data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}`;
}

/** The scene as tall as a phone post: the thing itself at the top, the ground under it darkened for the words. */
async function tall(code: string): Promise<string> {
  const look = readLook(code), [top, bottom] = look.colours;
  const [back, subject] = await Promise.all([look.back === null ? '' : part(`back${look.back}`), part(look.part)]);
  const mirror = look.mirror ? ' transform="translate(400 0) scale(-1 1)"' : '';
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1080" height="1350" viewBox="0 0 1080 1350"><defs>`
    + `<linearGradient id="bg" x2="0" y2="1"><stop stop-color="${top}"/><stop offset="1" stop-color="${bottom}"/></linearGradient>`
    + `<linearGradient id="dim" x2="0" y2="1"><stop offset=".26" stop-color="#07140d" stop-opacity="0"/><stop offset=".5" stop-color="#07140d" stop-opacity=".9"/><stop offset="1" stop-color="#07140d"/></linearGradient>`
    // The thing is a square: its two sides fade, or a hill ends in a straight line.
    + `<linearGradient id="sides" gradientUnits="userSpaceOnUse" x1="180" x2="900" y2="0"><stop stop-color="#000"/><stop offset=".14" stop-color="#fff"/><stop offset=".86" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient><mask id="soft"><rect width="1080" height="1350" fill="url(#sides)"/></mask></defs>`
    + `<rect width="1080" height="1350" fill="url(#bg)"/><g transform="translate(0 -160) scale(2.7)">${back.replaceAll('@', 'b')}</g><g mask="url(#soft)"><g transform="translate(180 -130) scale(1.8)"><g${mirror}>${subject.replaceAll('@', 's')}</g></g></g>`
    + `<rect width="1080" height="1350" fill="url(#dim)"/></svg>`;
  return `data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}`;
}

const cut = (s: string, max: number) => (s.length > max ? `${s.slice(0, max - 1).trimEnd()}…` : s);
const sizeOf = (n: number, small: boolean) => (small ? (n > 90 ? 42 : n > 55 ? 48 : 56) : n > 70 ? 56 : n > 36 ? 68 : 84);

/** One question as a post of its own (4 by 5, what Instagram shows largest). Its options, never which is right. */
export async function drawPost(c: { scene: string; kicker: string; title: string; options: string[]; code: string }): Promise<ArrayBuffer> {
  const [logo, font, more, pic] = await Promise.all([read('public/icon-192.png'), read('src/app/_share/Almarai-ExtraBold.ttf'), read('src/app/_share/noto-sans-latin-ext-800-normal.woff'), tall(c.scene)]);
  const bright = readLook(c.scene).colours[2], title = cut(c.title, 130), options = c.options.slice(0, 4).map((o) => cut(o, 34));
  return new ImageResponse(
    (
      <div style={{ width: '100%', height: '100%', display: 'flex', position: 'relative', color: '#ffffff', fontFamily: 'Almarai, Noto' }}>
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src={pic} width={1080} height={1350} style={{ position: 'absolute', top: 0, left: 0 }} alt="" />
        <div style={{ display: 'flex', flexDirection: 'column', justifyContent: 'space-between', width: 1080, height: 1350, padding: '56px 64px' }}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 42 }}>
            <div style={{ display: 'flex', alignItems: 'center', padding: '10px 28px 10px 10px', borderRadius: 26, background: 'rgba(7,20,13,.72)' }}>
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={`data:image/png;base64,${logo.toString('base64')}`} width={68} height={68} style={{ borderRadius: 18, marginRight: 18 }} alt="" />Academix</div>
            <div style={{ display: 'flex', padding: '14px 28px', borderRadius: 999, background: bright, color: '#10261a', fontSize: 34 }}>{cut(c.kicker, 30)}</div>
          </div>
          <div style={{ display: 'flex', flexDirection: 'column' }}>
            <div style={{ display: 'flex', fontSize: title.length > 80 ? 58 : title.length > 45 ? 66 : 80, lineHeight: 1.16, letterSpacing: -1, marginBottom: 34 }}>{title}</div>
            {options.map((o, i) => (
              <div key={o} style={{ display: 'flex', alignItems: 'center', height: 94, marginBottom: 16, padding: '0 20px', borderRadius: 26, background: 'rgba(255,255,255,.95)', color: '#10261a', fontSize: 40 }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', width: 58, height: 58, borderRadius: 16, marginRight: 22, background: bright, fontSize: 34 }}>{'ABCD'[i]}</div>{o}</div>
            ))}
            <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 22, fontSize: 34 }}><div style={{ display: 'flex', color: bright }}>Answer in the comments</div><div style={{ display: 'flex' }}>academix4u.com</div></div>
          </div>
        </div>
      </div>
    ),
    { width: 1080, height: 1350, fonts: [{ name: 'Almarai', data: font, weight: 800, style: 'normal' }, { name: 'Noto', data: more, weight: 800, style: 'normal' }] },
  ).arrayBuffer();
}

export async function drawCard(c: Card): Promise<ImageResponse> {
  const [logo, font, more, pic] = await Promise.all([read('public/icon-192.png'), read('src/app/_share/Almarai-ExtraBold.ttf'), read('src/app/_share/noto-sans-latin-ext-800-normal.woff'), c.story ? place(c.story) : scenery(c.scene)]);
  const bright = readLook(c.scene).colours[2], title = cut(c.title, 130), options = (c.options ?? []).slice(0, 4).map((o) => cut(o, 34)), pairs = options.length > 2 && options.every((o) => o.length <= 17);
  return new ImageResponse(
    (
      <div style={{ width: '100%', height: '100%', display: 'flex', position: 'relative', color: '#ffffff', fontFamily: 'Almarai, Noto' }}>
        {/* eslint-disable-next-line @next/next/no-img-element -- next/image does not exist inside a drawn picture */}
        <img src={pic} width={1200} height={630} style={{ position: 'absolute', top: 0, left: 0 }} alt="" />
        <div style={{ display: 'flex', flexDirection: 'column', justifyContent: 'space-between', width: c.story ? 660 : 760, height: 630, padding: '48px 0 48px 60px' }}>
          <div style={{ display: 'flex', alignItems: 'center', fontSize: 34 }}>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`data:image/png;base64,${logo.toString('base64')}`} width={60} height={60} style={{ borderRadius: 16, marginRight: 18 }} alt="" />
            Academix
            <div style={{ display: 'flex', marginLeft: 22, padding: '10px 20px', borderRadius: 999, background: bright, color: '#10261a', fontSize: 26 }}>{cut(c.kicker, 30)}</div>
          </div>
          <div style={{ display: 'flex', flexDirection: 'column' }}>
            {c.big ? <div style={{ display: 'flex', fontSize: 150, lineHeight: 1, letterSpacing: -6, color: bright, marginBottom: 14 }}>{c.big}</div> : null}
            <div style={{ display: 'flex', fontSize: sizeOf(title.length, options.length > 0 || Boolean(c.big) || Boolean(c.story)), lineHeight: 1.14, letterSpacing: -1 }}>{title}</div>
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
