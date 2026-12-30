// The pictures of places (public pages, the front page's cards): `node scripts/place-pictures.mjs`. One small file each in public/pictures,
// moving by itself, so a place only needs an address and can be given another picture without touching a page (src/lib/place-pictures.ts).
// Drawn as the feed's scenes are (feed-scenes.mjs): one subject inside x 20-380, y 120-480, and transform-only motion.
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const R = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('');
const dots = (colours, n = 26) => R(n, (i) => `<circle class="fall" style="animation-delay:${-i * 0.37}s;animation-duration:${4 + (i % 3)}s" cx="${(i * 67) % 400}" cy="0" r="${4 + (i % 3)}" fill="${colours[i % colours.length]}"/>`);
const stars = (n = 16) => R(n, (i) => `<circle class="${i % 3 ? '' : 'twinkle'}" cx="${(i * 97) % 400}" cy="${100 + ((i * 61) % 260)}" r="${i % 4 ? 2 : 4}" fill="#fff" opacity=".6"/>`);
const coin = (x, y, r = 34) => `<g transform="translate(${x} ${y})"><circle r="${r}" fill="#ffd65a"/><circle r="${r * 0.74}" fill="none" stroke="#c98a12" stroke-width="${r * 0.1}"/><path d="M${-r * 0.3} ${r * 0.38}L0 ${-r * 0.42} ${r * 0.3} ${r * 0.38}M${-r * 0.18} ${r * 0.12}H${r * 0.18}" fill="none" stroke="#9c6606" stroke-width="${r * 0.13}" stroke-linecap="round" stroke-linejoin="round"/></g>`;
const tick = (x, y, s, c) => `<path d="M${x - s} ${y}l${s * 0.7} ${s * 0.7} ${s * 1.3}-${s * 1.4}" fill="none" stroke="${c}" stroke-width="${s * 0.5}" stroke-linecap="round" stroke-linejoin="round"/>`;
const person = (x, y, s, skin, top, hair) => `<g transform="translate(${x} ${y}) scale(${s})"><path d="M-46 96Q-46 34 0 34T46 96Z" fill="${top}"/><rect x="-10" y="14" width="20" height="30" rx="9" fill="${skin}"/><circle r="29" fill="${skin}"/><path d="M-30 2Q-32-34 0-34T30 2Q18-14 0-14T-30 2Z" fill="${hair}"/><circle cx="-10" cy="4" r="3.4" fill="#1c1108"/><circle cx="10" cy="4" r="3.4" fill="#1c1108"/><path d="M-9 13Q0 21 9 13" fill="none" stroke="#1c1108" stroke-width="3" stroke-linecap="round"/></g>`;

const PICTURES = {
  // Answering a quiz: a phone with a picture, four choices and a beat.
  answer: ['#06302a', '#12936a', () => `${R(10, (i) => `<rect class="eq" style="animation-delay:${-i * 0.13}s;transform-origin:0 420px" x="${14 + i * 38}" y="${240 + (i % 3) * 26}" width="22" height="${180 - (i % 3) * 26}" rx="8" fill="#c8ff4d" opacity=".2"/>`)}
    <ellipse cx="200" cy="466" rx="120" ry="14" fill="#041d19" opacity=".6"/><g class="sway" style="transform-origin:200px 460px"><rect x="112" y="118" width="176" height="336" rx="30" fill="#07120f"/><rect x="122" y="128" width="156" height="316" rx="22" fill="#f6fbf7"/><path d="M122 150Q122 128 144 128H256Q278 128 278 150V262H122Z" fill="#ff7a3d"/><circle cx="232" cy="164" r="17" fill="#ffe08a"/><path d="M122 262 168 200 204 240 234 212 278 262Z" fill="#7a2a10"/>
    ${R(4, (i) => `<rect x="136" y="${278 + i * 39}" width="128" height="30" rx="15" fill="${i === 1 ? '#1c8f4a' : '#dfeae3'}"/><rect x="152" y="${290 + i * 39}" width="${[66, 54, 74, 48][i]}" height="6" rx="3" fill="${i === 1 ? '#fff' : '#9fb3a8'}"/>`)}${tick(244, 332, 8, '#c8ff4d')}</g>
    <g class="bounce"><path d="M328 196V150l34-9v46" fill="none" stroke="#c8ff4d" stroke-width="8" stroke-linejoin="round"/><ellipse cx="318" cy="198" rx="13" ry="10" fill="#c8ff4d"/><ellipse cx="352" cy="189" rx="13" ry="10" fill="#c8ff4d"/></g>`],
  // Making a quiz and sending it to friends.
  send: ['#0a2558', '#2f7fe6', () => `<circle cx="200" cy="300" r="176" fill="#7db8ff" opacity=".2"/><g class="breathe" style="transform-origin:150px 260px"><path d="M58 172H248Q276 172 276 200V286Q276 314 248 314H128L84 352V314H58Q30 314 30 286V200Q30 172 58 172Z" fill="#fff"/><path d="M126 222Q128 198 152 198T178 222Q178 238 153 246V258" fill="none" stroke="#0a2558" stroke-width="13" stroke-linecap="round"/><circle cx="153" cy="282" r="8.500" fill="#0a2558"/></g>
    <g class="bounce" style="animation-duration:2.2s"><path d="M196 348H334Q358 348 358 372V424Q358 448 334 448H322V478L286 448H196Q172 448 172 424V372Q172 348 196 348Z" fill="#c8ff4d"/>${tick(214, 398, 15, '#12401c')}<rect x="250" y="382" width="84" height="10" rx="5" fill="#5a8f1f"/><rect x="250" y="404" width="56" height="10" rx="5" fill="#5a8f1f"/></g>
    <g class="orbit" style="transform-origin:200px 300px"><path d="M286 178 380 136 346 226 326 194Z" fill="#fff"/><path d="M326 194 380 136 312 188Z" fill="#cfe2ff"/></g>`],
  // Practising: the target, hit in the middle.
  practise: ['#4a0f35', '#d0436f', () => `${stars()}<path d="M136 452 108 492M264 452 292 492" stroke="#7a2a10" stroke-width="15" stroke-linecap="round"/>${[[142, '#fff3ea'], [112, '#ff5a4d'], [82, '#fff3ea'], [52, '#ff5a4d'], [22, '#ffd65a']].map(([r, c]) => `<circle cx="200" cy="316" r="${r}" fill="${c}"/>`).join('')}<path d="M200 174A142 142 0 0 1 200 458 190 190 0 0 0 200 174Z" fill="#5c1030" opacity=".16"/>
    <g class="sway" style="transform-origin:200px 316px"><path d="M202 314 338 178" stroke="#2b1408" stroke-width="10" stroke-linecap="round"/><path d="M318 198 330 150 372 108 366 150 352 164 392 158 350 200 302 212Z" fill="#c8ff4d"/><circle cx="201" cy="315" r="7" fill="#2b1408"/></g>`],
  // Prizes: three places and a cup.
  podium: ['#231049', '#7a3fe0', () => `${dots(['#ffd65a', '#c8ff4d', '#ff7ab0', '#7df3ff'])}<ellipse cx="200" cy="476" rx="176" ry="16" fill="#160935"/><rect x="42" y="372" width="106" height="104" rx="10" fill="#c9cfe6"/><rect x="252" y="396" width="106" height="80" rx="10" fill="#e09a5f"/><rect x="142" y="326" width="116" height="150" rx="10" fill="#ffd65a"/><rect x="142" y="326" width="116" height="16" rx="8" fill="#ffeaa3"/>
    <g fill="none" stroke-width="11" stroke-linecap="round" stroke-linejoin="round"><path d="M188 388 204 376V438" stroke="#9c6606"/><path d="M80 412Q82 398 95 398T110 412Q110 422 80 446H112" stroke="#5a6288"/><path d="M290 422H318L302 436Q320 436 318 450T290 456" stroke="#7a4218"/></g>
    <g class="breathe" style="transform-origin:200px 250px"><path d="M146 166H122Q120 224 162 230M254 166H278Q280 224 238 230" fill="none" stroke="#e2a81f" stroke-width="13" stroke-linecap="round"/><path d="M144 146H256Q258 240 218 262V290H182V262Q142 240 144 146Z" fill="#ffc933"/><path d="M200 146H256Q258 240 218 262V290H200Z" fill="#e8a91c"/><rect x="160" y="288" width="80" height="26" rx="8" fill="#5c2f86"/><path d="M200 172l10 20 22 3-16 16 4 22-20-11-20 11 4-22-16-16 22-3Z" fill="#fff6d6"/></g>`],
  // Rewards for coming back: a present that opens.
  gift: ['#7a1a08', '#f2643a', () => `<circle cx="200" cy="290" r="170" fill="#ffd08a" opacity=".22"/><ellipse cx="200" cy="474" rx="150" ry="14" fill="#4a0f04" opacity=".6"/>
    <g class="bounce" style="animation-duration:1.9s">${coin(126, 196, 30)}</g><g class="bounce late" style="animation-duration:2.3s">${coin(282, 188, 26)}</g><g class="bounce later" style="animation-duration:2.1s">${coin(204, 156, 35)}</g>
    <rect x="84" y="300" width="232" height="170" rx="16" fill="#1c8f4a"/><path d="M200 300H300Q316 300 316 316V454Q316 470 300 470H200Z" fill="#15733a"/><rect x="178" y="300" width="44" height="170" fill="#ffd65a"/><g class="sway" style="transform-origin:84px 300px"><rect x="66" y="252" width="268" height="54" rx="14" fill="#27ab5b"/><rect x="178" y="252" width="44" height="54" fill="#ffe28a"/><path d="M200 254Q152 252 144 222T200 254Q248 252 256 222T200 254Z" fill="none" stroke="#ffe28a" stroke-width="15" stroke-linejoin="round"/></g>`],
  // A story you steer: one post, three ways to go.
  story: ['#2a1055', '#e0567f', () => `${stars()}<ellipse cx="200" cy="472" rx="120" ry="14" fill="#1a0a36" opacity=".6"/><rect x="188" y="150" width="24" height="318" rx="10" fill="#8a5a33"/><path d="M200 150H202Q212 150 212 160V458Q212 468 202 468H200Z" fill="#6d4526"/>
    <g class="sway" style="transform-origin:200px 200px"><path d="M92 170H290L330 201 290 232H92Q82 232 82 222V180Q82 170 92 170Z" fill="#ffd65a"/><path d="M112 201H262" stroke="#a8761a" stroke-width="12" stroke-linecap="round"/></g>
    <g class="sway" style="transform-origin:200px 280px;animation-delay:-1s"><path d="M308 250H110L70 281 110 312H308Q318 312 318 302V260Q318 250 308 250Z" fill="#7df3ff"/><path d="M138 281H288" stroke="#1c7f91" stroke-width="12" stroke-linecap="round"/></g>
    <g class="sway" style="transform-origin:200px 360px;animation-delay:-2s"><path d="M112 330H272L312 361 272 392H112Q102 392 102 382V340Q102 330 112 330Z" fill="#c8ff4d"/><path d="M132 361H246" stroke="#5c8c12" stroke-width="12" stroke-linecap="round"/></g>`],
  // Earning from questions: write one, get paid when it is used.
  write: ['#5b2f00', '#efa91f', () => `<circle cx="210" cy="290" r="172" fill="#fff0b5" opacity=".25"/><g transform="rotate(-5 180 300)"><rect x="72" y="146" width="210" height="286" rx="18" fill="#fffaf0"/><rect x="98" y="176" width="128" height="14" rx="7" fill="#c98a4a"/><rect x="98" y="202" width="92" height="14" rx="7" fill="#e6cfb0"/>${R(4, (i) => `<circle cx="110" cy="${252 + i * 42}" r="12" fill="${i === 2 ? '#1c8f4a' : '#ead9bf'}"/><rect x="134" y="${246 + i * 42}" width="${[104, 82, 112, 74][i]}" height="12" rx="6" fill="${i === 2 ? '#8fd0a4' : '#ead9bf'}"/>`)}${tick(110, 336, 7, '#fff')}</g>
    <g class="sway" style="transform-origin:236px 380px"><g transform="translate(236 380) rotate(42)"><path d="M-15-190H15V-42L0 0-15-42Z" fill="#ff6a3d"/><path d="M0-190H15V-42L0 0Z" fill="#d9481f"/><path d="M-15-42H15L0 0Z" fill="#ffe0b5"/><path d="M-5-14H5L0 0Z" fill="#2b1408"/><rect x="-15" y="-206" width="30" height="22" rx="6" fill="#ff9db0"/></g></g>${coin(306, 436, 38)}<g class="bounce" style="animation-duration:2s">${coin(338, 356, 27)}</g>`],
  // A group: a class, a church, a family, one table.
  group: ['#053b45', '#17a59b', () => `<circle cx="200" cy="290" r="172" fill="#9ff5e6" opacity=".2"/><g class="breathe" style="transform-origin:200px 240px"><rect x="116" y="126" width="168" height="112" rx="16" fill="#fff"/>${R(3, (i) => `<circle cx="140" cy="${152 + i * 30}" r="9" fill="${['#ffd65a', '#c9cfe6', '#e09a5f'][i]}"/><rect x="158" y="${147 + i * 30}" width="${[100, 76, 56][i]}" height="10" rx="5" fill="${['#1c8f4a', '#7fc79a', '#bfe0cb'][i]}"/>`)}</g>
    ${person(92, 330, 1.12, '#8a5230', '#ffcf3f', '#24120a')}${person(308, 330, 1.12, '#5f3418', '#ff6a5a', '#120a06')}${person(200, 316, 1.4, '#6d3d1f', '#fff1dc', '#1b0e07')}<path d="M-400 448H800V800H-400Z" fill="#043038"/>`],
  // Rules: the same for everyone.
  scales: ['#0f2745', '#3a7fbd', () => `<path d="M200 122 332 160V288Q332 402 200 470 68 402 68 288V160Z" fill="#8fd0ff" opacity=".18"/><ellipse cx="200" cy="466" rx="96" ry="13" fill="#081a30"/><path d="M150 460Q150 436 200 434T250 460Z" fill="#ffd65a"/><rect x="191" y="176" width="18" height="266" rx="9" fill="#ffd65a"/><circle cx="200" cy="172" r="18" fill="#ffe9a6"/>
    <g class="sway" style="transform-origin:200px 206px;animation-duration:4s"><rect x="74" y="198" width="252" height="16" rx="8" fill="#ffe28a"/>${[84, 316].map((x, i) => `<path d="M${x} 210 ${x - 48} 330M${x} 210 ${x + 48} 330" stroke="#ffe9a6" stroke-width="5" stroke-linecap="round"/><path d="M${x - 58} 328H${x + 58}Q${x + 50} 372 ${x} 372T${x - 58} 328Z" fill="${i ? '#ff7a4d' : '#c8ff4d'}"/>`).join('')}${person(84, 288, 0.52, '#8a5230', '#fff', '#24120a')}${person(316, 288, 0.52, '#5f3418', '#fff', '#120a06')}</g>`],
  // What a coin is worth: naira in, coins out.
  exchange: ['#07351c', '#1f9a52', () => `<circle cx="200" cy="300" r="176" fill="#b6ffce" opacity=".14"/><g fill="none" stroke="#c8ff4d" stroke-width="15" stroke-linecap="round" stroke-linejoin="round" class="breathe" style="transform-origin:200px 300px"><path d="M92 208Q140 136 224 148"/><path d="M206 122 232 149 204 174"/><path d="M308 392Q260 464 176 452"/><path d="M194 426 168 451 196 478"/></g>
    <g class="sway" style="transform-origin:140px 300px"><g transform="rotate(-8 140 300)"><rect x="42" y="240" width="190" height="112" rx="14" fill="#e9fff0"/><rect x="54" y="252" width="166" height="88" rx="9" fill="none" stroke="#1c8f4a" stroke-width="5"/><circle cx="137" cy="296" r="32" fill="#1c8f4a"/><path d="M125 314V278L149 314V278M116 290H158M116 302H158" fill="none" stroke="#fff" stroke-width="5.500" stroke-linecap="round" stroke-linejoin="round"/></g></g>
    <g class="bounce" style="animation-duration:2.400s"><ellipse cx="292" cy="336" rx="66" ry="10" fill="#042312" opacity=".4"/>${coin(292, 306, 64)}</g>`],
  // A role is climbed to.
  steps: ['#1a1258', '#4f63ea', () => `${stars(22)}${R(4, (i) => `<path d="M${28 + i * 86} ${446 - i * 62}H${114 + i * 86}V800H${28 + i * 86}Z" fill="${['#8fa0ff', '#aab6ff', '#c8d0ff', '#ffd65a'][i]}"/><path d="M${28 + i * 86} ${446 - i * 62}H${114 + i * 86}V${460 - i * 62}H${28 + i * 86}Z" fill="#fff" opacity=".55"/>`)}
    <path d="M330 262V124" stroke="#f3efe2" stroke-width="9" stroke-linecap="round"/><g class="flag" style="transform-origin:326px 150px"><path d="M326 126Q300 116 270 128T226 126V180Q250 190 276 180T326 184Z" fill="#c8ff4d"/>${tick(276, 154, 12, '#12401c')}</g><g class="bounce" style="animation-duration:1.600s">${person(152, 292, 0.92, '#6d3d1f', '#ff6a5a', '#1b0e07')}</g>`],
};

const MOVES = {
  spin: ['animation:spin 7s linear infinite', '@keyframes spin{to{transform:rotate(1turn)}}'], bounce: ['animation:bounce 1.6s ease-in-out infinite', '@keyframes bounce{50%{transform:translateY(-14px)}}'],
  eq: ['animation:eq .9s ease-in-out infinite', '@keyframes eq{50%{transform:scaleY(.42)}}'], sway: ['animation:sway 3s ease-in-out infinite', '@keyframes sway{50%{transform:rotate(3deg)}}'],
  twinkle: ['animation:twinkle 1.8s infinite', '@keyframes twinkle{50%{opacity:.12}}'], orbit: ['animation:orbit 6s ease-in-out infinite', '@keyframes orbit{50%{transform:rotate(-7deg) translate(-14px,8px)}}'],
  breathe: ['animation:breathe 2.6s ease-in-out infinite', '@keyframes breathe{50%{transform:scale(1.03)}}'], fall: ['animation:fall 5s linear infinite', '@keyframes fall{from{transform:translateY(60px)}to{transform:translateY(500px)}}'],
  flag: ['animation:flag 1.6s ease-in-out infinite', '@keyframes flag{50%{transform:skewY(4deg) scaleX(.96)}}'], late: ['animation-delay:-.7s', ''], later: ['animation-delay:-1.4s', ''],
};
const OUT = join(dirname(fileURLToPath(import.meta.url)), '../public/pictures');
mkdirSync(OUT, { recursive: true });
// The app draws a few of them too, standing still (flutter_svg has no CSS): only the ones it uses.
const APP = join(OUT, '../../../academix-app'), IN_APP = ['steps'];
if (existsSync(APP)) mkdirSync(join(APP, 'assets/pictures'), { recursive: true });
let all = 0;
for (const [name, [from, to, draw]] of Object.entries(PICTURES)) {
  const body = draw().replace(/\s*\n\s*/g, '').replace(/ class=""/g, '').replace(/(\d\.\d)00\b/g, '$1');
  const used = [...new Set([...body.matchAll(/class="([a-z ]+)"/g)].flatMap((m) => m[1].split(' ')))];
  for (const u of used) if (!MOVES[u]) throw new Error(`${name}: no motion called ${u}`);
  const css = used.map((u) => `.${u}{${MOVES[u][0]}}${MOVES[u][1]}`).join('') + '@media (prefers-reduced-motion:reduce){*{animation:none!important}}';
  // Never cropped: the whole subject shows in any shape of box, and the colours behind it reach past the edges.
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 100 400 400" width="400" height="400" preserveAspectRatio="xMidYMid meet"><style>${css}</style><defs><linearGradient id="g" x2="0" y2="1"><stop stop-color="${from}"/><stop offset="1" stop-color="${to}"/></linearGradient></defs><rect x="-2400" y="-400" width="5200" height="1400" fill="url(#g)"/>${body}</svg>\n`;
  writeFileSync(join(OUT, `${name}.svg`), svg); all += svg.length;
  if (IN_APP.includes(name) && existsSync(APP)) writeFileSync(join(APP, `assets/pictures/${name}.svg`), svg.replace(/<style>.*?<\/style>|<defs>.*?<\/defs>|<rect x="-2400"[^>]*>/g, '').replace(/ (class|style)="[^"]*"/g, ''));
}
console.log(Object.keys(PICTURES).length, 'pictures,', Math.round(all / 1024), 'KB in all');
