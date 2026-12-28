// Every subject on a different backdrop and colour set, to look at after drawing: `node scripts/scene-sheet.mjs <folder> [names...]`.
import { chromium } from 'playwright';
import { readFileSync } from 'node:fs';
const [out, ...only] = process.argv.slice(2);
if (!out) { console.log('where to? node scripts/scene-sheet.mjs <folder> [names...]'); process.exit(1); }
const { subjects, sets, wear, backs } = JSON.parse(readFileSync('src/lib/pictures/parts.json', 'utf8'));
const inner = (k) => readFileSync(`public/scenes/${k}.svg`, 'utf8').replace(/^<svg[^>]*>|<\/svg>\s*$/g, '');
const css = readFileSync('src/components/FeedScene/FeedScene.module.css', 'utf8').replace(/:global\(([^)]+)\)/g, '$1');
const names = Object.keys(subjects).filter((k) => !only.length || only.includes(k)), PER = 24;
const b = await chromium.launch(), p = await b.newPage({ viewport: { width: 1216, height: 830 } });
for (let n = 0; n * PER < names.length; n++) {
  const tiles = names.slice(n * PER, n * PER + PER).map((k, i) => {
    const s = subjects[k], c = sets[wear[s.of][i % 4]], id = `s${n}x${i}`;
    return `<div><svg class="live" viewBox="20 120 360 360" width="145" height="180" preserveAspectRatio="xMidYMid slice"><linearGradient id="${id}g" x2="0" y2="1"><stop stop-color="${c[0]}"/><stop offset="1" stop-color="${c[1]}"/></linearGradient><rect width="400" height="800" fill="url(#${id}g)"/>${s.whole ? '' : inner(`back${i % backs}`)}${inner(k).replaceAll('@', id)}</svg><br>${k}</div>`;
  });
  await p.setContent(`<style>${css} body{margin:6px;display:grid;align-content:start;grid-template-columns:repeat(8,145px);gap:6px;font:600 13px sans-serif} svg{border-radius:14px}</style>${tiles.join('')}`);
  await p.waitForTimeout(900);
  await p.screenshot({ path: `${out}/scenes-${n + 1}.png`, clip: { x: 0, y: 0, width: 1216, height: 630 } });
}
await b.close(); console.log(names.length, 'subjects');
