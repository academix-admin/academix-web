// The quiz pictures, drawn here once for web and app: `node scripts/feed-scenes.mjs`.
// A picture is put together from parts: a subject, a backdrop, a colour set, sometimes mirrored (scene-parts.mjs). The first twelve
// subjects are whole scenes of their own and take only the colours. Each part is one small file, loaded when it is first shown.
//   web: public/scenes/<part>.svg, moved by CSS classes (m-*), and src/lib/pictures/parts.json (words, colours).
//   app: ../academix-app/assets/scenes/<part>.json as layers, moved by a painter, and lib/features/feed/scene_parts.dart.
// Transform-only motion. `@` marks an id made unique per card.
import { writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join, dirname } from 'node:path';
import { BACKS, FAMILY_WORDS, NAMES, SCENE_WORDS, SETS, SUBJECTS, WEAR } from './scene-parts.mjs';

const R = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('');
const SCENES = {
  football: () => `<g class="beam"><path d="M30 60 230 470H-60Z" fill="#d9fff0" opacity=".13"/><path d="M370 60 170 470H460Z" fill="#d9fff0" opacity=".13"/></g>
    ${[30, 370].map((x) => `<g transform="translate(${x} 60)"><rect x="-34" y="-20" width="68" height="34" rx="6" fill="#0b2a2e"/>${R(6, (i) => `<circle cx="${-22 + (i % 3) * 22}" cy="${-10 + (i > 2 ? 14 : 0)}" r="6" fill="#f4ffe0"/>`)}</g>`).join('')}
    <path d="M-10 330Q200 280 410 330V400H-10Z" fill="#062a2c"/>${R(46, (i) => `<circle  cx="${(i * 37) % 400}" cy="${325 + ((i * 53) % 44)}" r="4" fill="${['#c8ff4d', '#fff', '#ff7a4d', '#4dd6c1'][i % 4]}" opacity=".75"/>`)}
    <path d="M-60 390H460L520 800H-120Z" fill="#12804a"/>${R(4, (i) => `<path d="M${-60 - i * 20} ${420 + i * 90}H${460 + i * 20}V${450 + i * 100}H${-70 - i * 20}Z" fill="#0f7142"/>`)}
    <ellipse cx="200" cy="452" rx="92" ry="16" fill="#07482a" class="shade"/><g class="bounce"><g class="spin" style="transform-origin:200px 320px"><circle cx="200" cy="320" r="104" fill="#f7faf5"/><clipPath id="fb"><circle cx="200" cy="320" r="104"/></clipPath><g clip-path="url(#fb)"><path d="M200 282 236 308 222 350H178L164 308Z" fill="#14211c"/>${R(5, (i) => `<path transform="rotate(${i * 72} 200 320)" d="M200 282V238M172 214H228L238 236 200 252 162 236Z" fill="#14211c" stroke="#14211c" stroke-width="5"/>`)}</g></g><path d="M118 384A104 104 0 0 0 296 360 104 104 0 0 1 118 384Z" fill="#0c3d33" opacity=".35"/></g>`,
  music: () => `${R(9, (i) => `<rect class="eq" style="animation-delay:${-i * 0.17}s;transform-origin:0 470px" x="${8 + i * 44}" y="150" width="30" height="320" rx="8" fill="#ff5f8f" opacity=".28"/>`)}
    <g class="spin slow" style="transform-origin:190px 300px"><circle cx="190" cy="300" r="142" fill="#170517"/>${[124, 106, 88, 70].map((r) => `<circle cx="190" cy="300" r="${r}" fill="none" stroke="#4b1c46" stroke-width="3"/>`).join('')}<path d="M190 158A142 142 0 0 1 300 210L232 268A54 54 0 0 0 190 246Z" fill="#fff" opacity=".12"/><circle cx="190" cy="300" r="52" fill="#ffd23e"/><path d="M190 300 226 264A52 52 0 0 1 238 320Z" fill="#ff7a2f"/><circle cx="190" cy="300" r="9" fill="#170517"/></g>
    <g class="arm" style="transform-origin:352px 150px"><circle cx="352" cy="150" r="24" fill="#f6dff0"/><circle cx="352" cy="150" r="10" fill="#8d2a63"/><path d="M352 150 338 300 288 356" fill="none" stroke="#f6dff0" stroke-width="10" stroke-linejoin="round" stroke-linecap="round"/><rect x="266" y="346" width="36" height="22" rx="5" transform="rotate(-46 284 357)" fill="#ffd23e"/></g>`,
  food: () => `<circle cx="200" cy="330" r="210" fill="#ff8a34" opacity=".45"/>${R(3, (i) => `<path class="steam" style="animation-delay:${-i * 0.9}s" d="M${140 + i * 60} 210q-26-34 0-66t0-66" fill="none" stroke="#ffe9cf" stroke-width="12" stroke-linecap="round" opacity=".5"/>`)}
    <path d="M78 300Q96 214 200 208T322 300Z" fill="#ff5a1f"/>${R(60, (i) => `<ellipse cx="${100 + ((i * 47) % 200)}" cy="${294 - ((i * 29) % (70 - Math.abs(((i * 47) % 200) - 100) * 0.55))}" rx="8" ry="3.4" transform="rotate(${(i * 61) % 180} ${100 + ((i * 47) % 200)} 268)" fill="${i % 3 ? '#ffb066' : '#ffd9a0'}"/>`)}
    <g fill="#2f7d32"><path d="M176 236q22-28 46-8-20 20-46 8Z"/><path d="M226 250q22-24 40 0-22 14-40 0Z"/></g><circle cx="150" cy="262" r="13" fill="#c81e1e"/><circle cx="262" cy="276" r="11" fill="#c81e1e"/>
    <path d="M54 296H346L322 430Q316 462 280 462H120Q84 462 78 430Z" fill="#2b1a18"/><path d="M54 296H346L342 318H58Z" fill="#4b302b"/><path d="M96 330 112 440" stroke="#7a544b" stroke-width="10" stroke-linecap="round"/><rect x="18" y="322" width="48" height="22" rx="11" fill="#4b302b"/><rect x="334" y="322" width="48" height="22" rx="11" fill="#4b302b"/>
    <g class="stir" style="transform-origin:300px 260px"><path d="M286 268 366 110" stroke="#e9b77a" stroke-width="18" stroke-linecap="round"/></g>`,
  nigeria: () => `<circle class="rise" cx="250" cy="250" r="96" fill="#ffd77a"/><path d="M-10 380Q60 330 130 360T410 340V800H-10Z" fill="#4f7d35"/>
    <path d="M10 430Q20 236 126 196T268 250Q318 330 326 430Z" fill="#8a4b22"/><path d="M126 196Q200 170 268 250 318 330 326 430H214Q236 290 126 196Z" fill="#67350f"/>${R(5, (i) => `<path d="M${70 + i * 34} ${250 - i * 8}Q${60 + i * 36} 340 ${64 + i * 40} 428" fill="none" stroke="#b06c3a" stroke-width="5" opacity=".55"/>`)}
    <path d="M-10 420Q120 380 230 420T410 410V800H-10Z" fill="#2c5a2a"/>
    <path d="M320 462V150" stroke="#f3efe2" stroke-width="8" stroke-linecap="round"/><g class="flag" style="transform-origin:320px 190px"><path d="M316 156q-22 10-42 0v68q20 10 42 0Z" fill="#118a45"/><path d="M274 156q-20-10-42 0v68q22-10 42 0Z" fill="#fff"/><path d="M232 156q-22 10-42 0v68q20 10 42 0Z" fill="#118a45"/></g>
    <g class="drift" fill="none" stroke="#3a2510" stroke-width="5" stroke-linecap="round"><path d="M70 130q12-14 24 0 12-14 24 0"/><path d="M120 100q9-11 18 0 9-11 18 0"/></g>`,
  science: () => `${R(60, (i) => `<circle class="${i % 12 ? '' : 'twinkle'}" cx="${(i * 71) % 400}" cy="${(i * 113) % 520}" r="${i % 7 ? 1.6 : 3}" fill="#fff" opacity=".8"/>`)}
    <ellipse cx="200" cy="300" rx="190" ry="54" fill="none" stroke="#7df3ff" stroke-width="3" opacity=".5" transform="rotate(-18 200 300)"/><circle cx="200" cy="300" r="112" fill="#ffb347"/><clipPath id="pl"><circle cx="200" cy="300" r="112"/></clipPath><g clip-path="url(#pl)"><g class="slide">${R(7, (i) => `<path d="M-100 ${200 + i * 34}q60-22 130 0t130 0 130 0 130 0 130 0v16q-60 18-130 0t-130 0-130 0-130 0-130 0Z" fill="${i % 2 ? '#ff7a45' : '#ffd38a'}" opacity=".75"/>`)}</g><path d="M200 188A112 112 0 0 1 200 412 170 170 0 0 0 200 188Z" fill="#5a1f4f" opacity=".5"/></g>
    <g class="orbit" style="transform-origin:200px 300px"><circle cx="374" cy="244" r="20" fill="#7df3ff"/><circle cx="380" cy="238" r="7" fill="#d9fbff"/></g>`,
  skills: () => `<circle cx="306" cy="150" r="52" fill="#ffcf3f"/><path d="M-10 330 70 250 140 312 230 220 410 340V420H-10Z" fill="#0b5877"/><path d="M-10 360H410V800H-10Z" fill="#2f9e74"/><path d="M160 360H240L420 800H-20Z" fill="#2b3a45"/><g class="road">${R(8, (i) => `<path d="M${198 - i * 1.6} ${330 + i * 62}h${4 + i * 3}l${1 + i} ${30 + i * 3}h${-6 - i * 5}Z" fill="#fff"/>`)}</g>
    <g class="hum"><ellipse cx="200" cy="458" rx="112" ry="14" fill="#14202a"/><path d="M110 372Q124 300 148 296H252Q276 300 290 372Z" fill="#e23b2e"/><path d="M134 366Q142 316 156 314H244Q258 316 266 366Z" fill="#bfeaf7"/><path d="M200 314H244Q258 316 266 366H222Z" fill="#8fcfe4"/><rect x="92" y="364" width="216" height="70" rx="22" fill="#e23b2e"/><rect x="92" y="402" width="216" height="32" rx="14" fill="#b3271d"/><rect x="104" y="378" width="38" height="18" rx="8" fill="#ffe27a"/><rect x="258" y="378" width="38" height="18" rx="8" fill="#ffe27a"/><rect x="164" y="404" width="72" height="20" rx="4" fill="#f5f5f0"/><rect x="106" y="428" width="38" height="30" rx="8" fill="#121a20"/><rect x="256" y="428" width="38" height="30" rx="8" fill="#121a20"/></g>
    <g class="sway" style="transform-origin:58px 460px"><path d="M58 460V290" stroke="#e8edf0" stroke-width="8"/><path d="M58 196 106 282H10Z" fill="#fff" stroke="#e23b2e" stroke-width="13" stroke-linejoin="round"/><path d="M58 226V252" stroke="#14202a" stroke-width="9" stroke-linecap="round"/><circle cx="58" cy="268" r="5" fill="#14202a"/></g>`,
  nature: () => `<circle class="rise" cx="300" cy="170" r="76" fill="#fff0b0"/><path d="M-10 390Q120 340 410 380V800H-10Z" fill="#9c6510"/><path d="M62 400Q58 300 70 230" stroke="#4a2a08" stroke-width="13" fill="none"/><g class="sway" style="transform-origin:70px 300px"><ellipse cx="64" cy="216" rx="92" ry="22" fill="#5d6b12"/><ellipse cx="96" cy="196" rx="62" ry="18" fill="#7a8a1c"/></g>
    <g class="breathe" style="transform-origin:216px 330px">${R(16, (i) => `<path transform="rotate(${i * 22.5} 216 324)" d="M190 220Q216 156 242 220Z" fill="${i % 2 ? '#8a3a08' : '#b2520d'}"/>`)}<circle cx="216" cy="324" r="112" fill="#a3480b"/><circle cx="150" cy="250" r="26" fill="#f0a63a"/><circle cx="282" cy="250" r="26" fill="#f0a63a"/><path d="M134 310Q138 238 216 236T298 310Q296 410 216 416T134 310Z" fill="#f6b64a"/><path d="M216 236Q294 238 298 310 296 410 216 416Z" fill="#e39a2c"/><ellipse cx="216" cy="374" rx="50" ry="34" fill="#fde2ae"/><path d="M194 340H238Q236 362 216 366 196 362 194 340Z" fill="#4a1d08"/><path d="M216 366V382M216 382Q200 396 186 386M216 382Q232 396 246 386" stroke="#4a1d08" stroke-width="5" fill="none" stroke-linecap="round"/><g class="blink" style="transform-origin:216px 304px"><circle cx="178" cy="304" r="11" fill="#2c1206"/><circle cx="254" cy="304" r="11" fill="#2c1206"/><circle cx="182" cy="300" r="4" fill="#fff"/><circle cx="258" cy="300" r="4" fill="#fff"/></g></g>`,
  money: () => `${R(9, (i) => `<g class="fall" style="animation-delay:${-i * 0.61}s;animation-duration:${3.6 + (i % 3)}s"><ellipse cx="${30 + ((i * 83) % 350)}" cy="0" rx="18" ry="${i % 2 ? 18 : 9}" fill="#ffd65a"/><ellipse cx="${30 + ((i * 83) % 350)}" cy="0" rx="11" ry="${i % 2 ? 11 : 5}" fill="#e2a81f"/></g>`)}
    <ellipse cx="200" cy="462" rx="176" ry="20" fill="#06280f"/>${[[92, 4], [200, 9], [308, 6]].map(([x, n]) => R(n, (i) => `<g transform="translate(${x} ${450 - i * 25})"><path d="M-50 0V-20A50 15 0 0 0 50-20V0A50 15 0 0 1-50 0Z" fill="#c98a12"/><path d="M10 14V-6A50 15 0 0 0 50-20V0A50 15 0 0 1 10 14Z" fill="#9c6606"/><ellipse cy="-20" rx="50" ry="15" fill="#ffd65a"/><ellipse cy="-20" rx="36" ry="10" fill="none" stroke="#c98a12" stroke-width="3"/></g>`)).join('')}
    <path class="grow" d="M200 206Q204 160 200 118" stroke="#8be07a" stroke-width="9" fill="none" stroke-linecap="round"/><g class="sway" style="transform-origin:200px 160px"><path d="M200 160Q150 158 142 108 194 106 200 160Z" fill="#6bcf5b"/><path d="M200 140Q206 88 262 90 262 140 200 140Z" fill="#8be07a"/></g>`,
  maths: () => `<circle cx="200" cy="300" r="190" fill="#3f7be0" opacity=".3"/><g fill="none" stroke="#bcd6ff" stroke-width="7" stroke-linecap="round" opacity=".55"><path d="M44 130h34M61 113v34"/><path d="M322 120l24 24M346 120l-24 24"/><path d="M330 520h34"/><path d="M40 520h34M40 534h34"/></g>
    <rect x="62" y="172" width="276" height="272" rx="26" fill="#7a3d12"/><rect x="82" y="192" width="236" height="232" rx="12" fill="#ffe7bd"/>${R(5, (i) => `<path d="M82 ${220 + i * 44}H318" stroke="#b98a4e" stroke-width="6"/>`)}<path d="M62 420V416H338V420Q338 444 312 444H88Q62 444 62 420Z" fill="#562808"/>
    ${R(5, (i) => `<g class="${['bead', 'bead late', 'bead', 'bead late', 'bead'][i]}">${R(i % 2 ? 3 : 4, (k) => `<ellipse cx="${108 + k * 31}" cy="${220 + i * 44}" rx="14" ry="18" fill="${['#e23b2e', '#1c8f4a', '#2f6fe0', '#f2a516', '#8a3fd1'][i]}"/><ellipse cx="${104 + k * 31}" cy="${213 + i * 44}" rx="4" ry="6" fill="#fff" opacity=".5"/>`)}</g>${R(i % 2 ? 2 : 1, (k) => `<ellipse cx="${292 - k * 31}" cy="${220 + i * 44}" rx="14" ry="18" fill="${['#e23b2e', '#1c8f4a', '#2f6fe0', '#f2a516', '#8a3fd1'][i]}"/>`)}`)}`,
  words: () => `<circle cx="200" cy="280" r="180" fill="#ff8fae" opacity=".22"/><g fill="none" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"><g class="steam"><path d="M112 214 134 150 156 214M120 194H148" stroke="#ffe0a3"/></g><g class="steam late"><path d="M192 150V214H212Q232 212 230 196 228 184 212 182 226 178 224 164 222 150 206 150H192M192 182H212" stroke="#fff"/></g><g class="steam later"><path d="M300 160Q284 144 268 156 254 168 256 186 260 212 282 214 294 214 302 204" stroke="#ffb3c6"/></g></g>
    <ellipse cx="200" cy="452" rx="150" ry="14" fill="#2b0719"/><path d="M36 270Q120 244 200 282 280 244 364 270V436Q280 410 200 446 120 410 36 436Z" fill="#7d1f3f"/><path d="M50 258Q126 236 200 272V430Q126 396 50 420Z" fill="#fff6e6"/><path d="M350 258Q274 236 200 272V430Q274 396 350 420Z" fill="#ffe9c9"/>${R(5, (i) => `<path d="M72 ${290 + i * 24}Q128 ${274 + i * 24} 180 ${298 + i * 24}" fill="none" stroke="#c9a27c" stroke-width="5" stroke-linecap="round" opacity=".7"/><path d="M328 ${290 + i * 24}Q272 ${274 + i * 24} 220 ${298 + i * 24}" fill="none" stroke="#b98a62" stroke-width="5" stroke-linecap="round" opacity=".7"/>`)}<path d="M300 250V330L314 316 328 330V252Z" fill="#e23b2e"/>`,
  tech: () => `<g fill="none" stroke="#54e0d0" stroke-width="5" opacity=".45"><path d="M-10 180H70L110 220V280"/><path d="M410 150H330L292 190V250"/><path d="M-10 440H60L96 404"/><path d="M410 420H340L304 384"/></g>${[[70, 180], [330, 150], [60, 440], [340, 420]].map(([x, y]) => `<circle class="twinkle" cx="${x}" cy="${y}" r="10" fill="#8dffd9"/>`).join('')}
    <g class="hum"><path d="M200 204V160" stroke="#d6e6ee" stroke-width="10" stroke-linecap="round"/><circle cx="200" cy="148" r="17" fill="#ff7a45"/><path d="M96 432Q96 392 136 392H264Q304 392 304 432V470H96Z" fill="#9fb8c6"/><path d="M200 392H264Q304 392 304 432V470H200Z" fill="#7f9baa"/><circle cx="200" cy="432" r="16" fill="#ffd23e"/><rect x="66" y="262" width="30" height="66" rx="14" fill="#7f9baa"/><rect x="304" y="262" width="30" height="66" rx="14" fill="#6b8796"/><rect x="88" y="200" width="224" height="182" rx="52" fill="#eaf3f7"/><path d="M200 200H260Q312 200 312 252V330Q312 382 260 382H200Z" fill="#cfdfe7"/><rect x="112" y="230" width="176" height="116" rx="36" fill="#0b2733"/></g>
    <g class="blink" style="transform-origin:200px 278px"><rect x="142" y="258" width="30" height="42" rx="15" fill="#8dffd9"/><rect x="228" y="258" width="30" height="42" rx="15" fill="#8dffd9"/></g><path d="M172 318Q200 334 228 318" fill="none" stroke="#8dffd9" stroke-width="7" stroke-linecap="round"/>`,
  world: () => `<g class="drift" fill="#fff" opacity=".5"><ellipse cx="60" cy="150" rx="46" ry="14"/><ellipse cx="84" cy="138" rx="28" ry="13"/></g><circle cx="200" cy="312" r="150" fill="#8fd0ff" opacity=".25"/><circle cx="200" cy="312" r="126" fill="#2c8be6"/>
    <path d="M160 226Q190 210 222 220L254 232Q260 254 276 268L294 280Q286 300 268 314 262 338 248 362 236 386 216 390 202 374 200 346 198 324 186 308L156 304Q134 292 136 264 142 240 160 226Z" fill="#4fbf5a"/><path d="M222 220 254 232Q260 254 276 268L294 280Q286 300 268 314 262 338 248 362 236 386 216 390 240 330 236 290 234 250 222 220Z" fill="#37a048"/><path d="M104 232Q92 256 92 276 112 262 108 236Z" fill="#4fbf5a"/><path d="M296 352Q304 344 302 332 290 340 288 354Z" fill="#4fbf5a"/><circle cx="188" cy="270" r="8" fill="#fff"/><circle cx="188" cy="270" r="4" fill="#e23b2e"/>
    <path d="M200 186A126 126 0 0 1 200 438 190 190 0 0 0 200 186Z" fill="#0a2f66" opacity=".35"/><ellipse cx="200" cy="312" rx="184" ry="60" fill="none" stroke="#fff3a8" stroke-width="4" stroke-dasharray="4 16" stroke-linecap="round" transform="rotate(-16 200 312)"/>
    <g class="orbit" style="transform-origin:200px 312px"><g transform="translate(366 262) rotate(18)"><path d="M-34 0Q-34-9-20-9H22Q38-8 42 0 38 8 22 9H-20Q-34 9-34 0Z" fill="#fff"/><path d="M-2-6 14-36H24L16-6ZM-2 6 14 36H24L16 6Z" fill="#dfe9f5"/><path d="M-32-3-42-20H-34L-22-6Z" fill="#e23b2e"/></g></g>`,
};

const HERE = dirname(fileURLToPath(import.meta.url));
const tidy = (svg) => svg.replace(/\s*\n\s*/g, '').replace(/ class=""/g, '').replace(/id="(fb|pl)"/g, 'id="@$1"').replace(/#(fb|pl)\b/g, '#@$1');
const WEB = join(HERE, '../public/scenes'), LIB = join(HERE, '../src/lib/pictures');
const parts = Object.fromEntries([...Object.entries(SCENES), ...Object.entries(SUBJECTS).map(([k, v]) => [k, v.svg]), ...BACKS.map((f, i) => [`back${i}`, f])].map(([k, f]) => [k, tidy(f())]));
for (const k of Object.keys(parts)) if (!/^[a-z]{2,20}$/.test(k.replace(/^back\d$/, 'back'))) throw new Error(`part name: ${k}`);
mkdirSync(WEB, { recursive: true }); mkdirSync(LIB, { recursive: true });
for (const [key, svg] of Object.entries(parts))
  writeFileSync(join(WEB, `${key}.svg`), `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 800">${svg.replace(/class="([a-z ]+)"/g, (_, c) => `class="${c.split(' ').map((x) => `m-${x}`).join(' ')}"`)}</svg>\n`);
// The first twelve are their family's own scene: they come with their background, and none can be mirrored (flags, letters).
const index = { sets: SETS, wear: WEAR, families: FAMILY_WORDS, backs: BACKS.length,
  subjects: Object.fromEntries([...Object.keys(SCENES).map((k) => [k, { name: NAMES[k], of: k, words: SCENE_WORDS[k], whole: true }]), ...Object.entries(SUBJECTS).map(([k, v]) => [k, { name: NAMES[k], of: v.of, words: v.words, ...(v.turn === false ? { turn: false } : {}) }])]) };
writeFileSync(join(LIB, 'parts.json'), JSON.stringify(index, null, 1) + '\n');

// ---- the app: flutter_svg draws but does not move, so each moving group becomes its own layer.
const MOVES = /^(spin|slow|bounce|shade|eq|arm|sway|stir|steam|rise|drift|twinkle|slide|orbit|road|hum|breathe|blink|fall|flag|beam|grow|pop|bead|late|later)$/;
function parse(src) { // our own SVG only: tags, attributes, no text
  const root = { tag: '', attrs: '', kids: [] }, stack = [root];
  for (const m of src.matchAll(/<(\/?)([a-zA-Z]+)([^<>]*?)(\/?)>/g)) {
    if (m[1]) { stack.pop(); continue; }
    const node = { tag: m[2], attrs: m[3], kids: [] }; stack.at(-1).kids.push(node); if (!m[4]) stack.push(node);
  }
  return root.kids;
}
const attr = (a, n) => new RegExp(`(?:^|\\s)${n}="([^"]*)"`).exec(a)?.[1];
const still = (n) => `<${n.tag}${n.attrs.replace(/ class="[^"]*"/, '').replace(/ style="[^"]*"/, '')}${n.kids.length ? `>${n.kids.map(still).join('')}</${n.tag}>` : '/>'}`;
const moves = (n) => { const c = (attr(n.attrs, 'class') ?? '').split(' ').filter((x) => MOVES.test(x) && !['beam', 'grow'].includes(x)); return c.length ? c : null; };
const anyMove = (n) => Boolean(moves(n)) || n.kids.some(anyMove);
// `look`: the colours and line style a taken-apart parent gave its children.
function layers(nodes, look = '') {
  const out = []; let run = '';
  const dress = (svg) => (look ? `<g${look}>${svg}</g>` : svg);
  const flush = () => { if (run) out.push({ svg: dress(run) }); run = ''; };
  for (const n of nodes) {
    if (!anyMove(n)) { run += still(n); continue; }
    const c = moves(n), style = attr(n.attrs, 'style') ?? '';
    // A clipped or transformed parent keeps its moving child still: the clip matters more than the drift inside it.
    if (!c && /clip-path|transform=/.test(n.attrs)) { run += still(n); continue; }
    flush();
    const o = /transform-origin:\s*(-?[\d.]+)(?:px)? (-?[\d.]+)px/.exec(style), d = /animation-delay:(-?[\d.]+)s/.exec(style), long = /animation-duration:([\d.]+)s/.exec(style);
    const bare = { ...n, attrs: n.attrs.replace(/ class="[^"]*"/, '').replace(/ style="[^"]*"/, '') };
    const inner = n.kids.some(anyMove) ? { layers: layers(n.kids, look + (n.attrs.match(/ (?:fill|stroke|opacity)[a-z-]*="[^"]*"/g) ?? []).join('')) } : { svg: dress(still(bare)) };
    out.push(c ? { move: c[0], ...(c[1] ? { mod: c[1] } : {}), ...(o ? { x: +o[1], y: +o[2] } : {}), ...(d ? { delay: +d[1] } : {}), ...(long ? { dur: +long[1] } : {}), ...inner } : { move: 'none', ...inner });
  }
  flush();
  return out;
}
const APP = join(HERE, '../../academix-app');
if (existsSync(APP)) {
  mkdirSync(join(APP, 'assets/scenes'), { recursive: true });
  for (const [key, svg] of Object.entries(parts)) writeFileSync(join(APP, `assets/scenes/${key}.json`), JSON.stringify({ layers: layers(parse(svg.replace(/@/g, ''))) }) + '\n');
  const colour = (h) => `Color(0xff${h.slice(1)})`, words = (w) => `r'${w}'`;
  writeFileSync(join(APP, 'lib/features/feed/scene_parts.dart'), `// Written by academix-web/scripts/feed-scenes.mjs: change it there, never here.
import 'dart:ui';

typedef ScenePart = ({String en, String fr, String of, String words, bool whole, bool turn});
const int sceneBacks = ${BACKS.length};

/// [top, bottom, bright].
const Map<String, List<Color>> sceneSets = {
${Object.entries(SETS).map(([k, v]) => `  '${k}': [${v.map(colour).join(', ')}],`).join('\n')}
};
const Map<String, List<String>> sceneWear = {
${Object.entries(WEAR).map(([k, v]) => `  '${k}': [${v.map((x) => `'${x}'`).join(', ')}],`).join('\n')}
};

/// A topic's name to its family: the first line that matches wins.
const List<(String, String)> sceneFamilies = [
${FAMILY_WORDS.map(([k, w]) => `  ('${k}', ${words(w)}),`).join('\n')}
];
const Map<String, ScenePart> sceneParts = {
${Object.entries(index.subjects).map(([k, v]) => `  '${k}': (en: ${JSON.stringify(v.name[0])}, fr: ${JSON.stringify(v.name[1])}, of: '${v.of}', words: ${words(v.words)}, whole: ${!!v.whole}, turn: ${!v.whole && v.turn !== false}),`).join('\n')}
};
`);
}
console.log(Object.keys(index.subjects).length, 'subjects,', BACKS.length, 'backdrops,', Math.round(Object.values(parts).join('').length / 1024), 'KB');
