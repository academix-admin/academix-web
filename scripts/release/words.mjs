// Every word on the website in both languages, with the same blanks to fill, and every word the code asks for by name is there.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../..'), read = (l) => JSON.parse(readFileSync(join(ROOT, `src/i18n/${l}.json`), 'utf8')), en = read('en'), fr = read('fr'), bad = [];
const blanks = (s) => [...new Set(String(s).match(/\{\w+\}/g) ?? [])].sort().join(' ');
for (const k of new Set([...Object.keys(en), ...Object.keys(fr)])) {
  if (!(k in en) || !(k in fr)) bad.push(`${k}: not in ${k in en ? 'French' : 'English'}`);
  else if (!String(en[k]).trim() || !String(fr[k]).trim()) bad.push(`${k}: empty`);
  else if (blanks(en[k]) !== blanks(fr[k])) bad.push(`${k}: English fills ${blanks(en[k]) || 'nothing'}, French ${blanks(fr[k]) || 'nothing'}`);
}
const files = (d) => readdirSync(d, { withFileTypes: true }).flatMap((x) => (x.isDirectory() ? files(join(d, x.name)) : /\.tsx?$/.test(x.name) && !/\.test\./.test(x.name) ? [join(d, x.name)] : []));
for (const f of files(join(ROOT, 'src'))) {
  const text = readFileSync(f, 'utf8'); if (!text.includes('LanguageContext')) continue;
  for (const m of text.matchAll(/(?<![\w.])t\(\s*'([a-zA-Z0-9_]+)'/g)) if (!(m[1] in en)) bad.push(`${relative(ROOT, f).replaceAll('\\', '/')}: asks for "${m[1]}", which is in no language`);
}
console.log(bad.length ? bad.map((b) => 'FAIL ' + b).join('\n') : `ok   ${Object.keys(en).length} words, in both languages`);
process.exitCode = bad.length ? 1 : 0;
