// Does every question the screens ask the database exist there, with those names? The database refuses a function it does not have,
// or one asked with a name it does not know, and a person sees only "try again". This reads the code, asks nothing and connects nowhere.
//   node scripts/release/contracts.mjs                     the website
//   node scripts/release/contracts.mjs ../academix-app/lib ../academix-manangement/src
// A new function goes live first, then `supabase-export` is refreshed, then the screen that uses it is released.
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../..'), ts = createRequire(import.meta.url)('typescript');
const MIRROR = join(ROOT, 'supabase-export/functions/public');

/** The parts of a list, split at its own commas and not at those inside brackets or quotes. */
function parts(s) {
  const out = []; let deep = 0, quote = false, from = 0;
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (c === "'") quote = !quote; else if (quote) continue;
    else if ('([{'.includes(c)) deep++; else if (')]}'.includes(c)) deep--;
    else if (c === ',' && !deep) { out.push(s.slice(from, i)); from = i + 1; }
  }
  return [...out, s.slice(from)].map((x) => x.trim()).filter(Boolean);
}
/** From an opening bracket to the one that closes it. */
function inside(s, open) {
  let deep = 0, quote = false;
  for (let i = open; i < s.length; i++) {
    const c = s[i];
    if (c === "'" && s[i - 1] !== '\\') quote = !quote; else if (quote) continue;
    else if ('([{'.includes(c)) deep++; else if (')]}'.includes(c) && --deep === 0) return s.slice(open + 1, i);
  }
  return '';
}

/** name -> the ways it can be asked: which names it takes, and which it must have. */
export function liveFunctions(dir = MIRROR) {
  const all = new Map();
  for (const f of readdirSync(dir).filter((x) => x.endsWith('.sql'))) {
    const sql = readFileSync(join(dir, f), 'utf8');
    for (const m of sql.matchAll(/CREATE OR REPLACE FUNCTION public\.("?)([a-z0-9_]+)\1\(/gi)) {
      const takes = parts(inside(sql, m.index + m[0].length - 1)).filter((a) => !/^OUT /i.test(a)).map((a) => ({ name: a.replace(/^(IN|INOUT|VARIADIC) /i, '').split(/\s+/)[0].replaceAll('"', ''), must: !/ DEFAULT /i.test(a) }));
      all.set(m[2], [...(all.get(m[2]) ?? []), takes]);
    }
  }
  return all;
}

const files = (dir, ends) => readdirSync(dir, { withFileTypes: true }).flatMap((d) => (d.isDirectory() ? files(join(dir, d.name), ends) : ends.test(d.name) && !/\.test\.tsx?$/.test(d.name) ? [join(dir, d.name)] : []));
const isName = (s) => /^_?[a-z][a-z0-9]*(_[a-z0-9]+)+$/.test(s);

/** Every question in a TypeScript file: `.rpc('name', { … })`, or any helper called with a name and an object of `p_` words. */
export function asksInTs(text, file = 'x.tsx') {
  const src = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, file.endsWith('x') ? ts.ScriptKind.TSX : ts.ScriptKind.TS), found = [];
  const names = (n) => (ts.isStringLiteralLike(n) ? [n.text] : ts.isConditionalExpression(n) ? [...names(n.whenTrue), ...names(n.whenFalse)] : ts.isParenthesizedExpression(n) ? names(n.expression) : []);
  const visit = (n) => {
    if (ts.isCallExpression(n) && n.arguments.length) {
      const direct = ts.isPropertyAccessExpression(n.expression) && n.expression.name.text === 'rpc', said = names(n.arguments[0]).filter(isName), box = n.arguments[1];
      const object = box && ts.isObjectLiteralExpression(box) ? box : null;
      const open = !!object?.properties.some((p) => ts.isSpreadAssignment(p)), keys = object?.properties.filter((p) => !ts.isSpreadAssignment(p)).map((p) => p.name?.text ?? p.name?.getText(src)) ?? [];
      const ours = direct || (keys.length > 0 && keys.every((k) => /^p_/.test(k)));
      if (ours) for (const name of said) found.push({ name, keys, known: direct && (!box || (!!object && !open)), line: src.getLineAndCharacterOfPosition(n.getStart(src)).line + 1 });
    }
    ts.forEachChild(n, visit);
  };
  visit(src);
  return found;
}
/** The same in a Dart file: `.rpc('name', params: { 'p_x': … })`, or a helper given the name and a map of `p_` words. */
export function asksInDart(code) {
  const text = code.replace(/^[ \t]*\/\/.*$/gm, '');   // what is commented out asks nothing
  const found = [];
  for (const m of text.matchAll(/([A-Za-z_]+)(?:<[^>(]*>)?\(\s*'([a-z0-9_]+)'/g)) {
    if (!isName(m[2])) continue;
    const all = parts(inside(text, m.index + m[0].indexOf('('))), direct = m[1] === 'rpc', box = all.slice(1).map((x) => x.replace(/^params:\s*/, '').replace(/^(const\s*)?(<[^>]*>)?\s*/, '')).find((x) => x.startsWith('{'));
    const said = box ? parts(inside(box, 0)) : [], keys = said.map((x) => x.match(/^(?:if\s*\(.*\)\s*)?'([a-z0-9_]+)'\s*:/s)?.[1]);
    if (direct || (keys.length > 0 && keys.every((k) => !k || /^p_/.test(k)) && keys.some(Boolean))) found.push({ name: m[2], keys: keys.filter(Boolean), known: direct && (all.length === 1 || (/^params:/.test(all[1]) && !!box && keys.every(Boolean) && !said.some((x) => x.startsWith('if')))), line: text.slice(0, m.index).split('\n').length });
  }
  return found;
}

export function wrong(ask, live) {
  const ways = live.get(ask.name);
  if (!ways) return 'the database has no function of this name';
  const extra = (w) => ask.keys.filter((k) => !w.some((a) => a.name === k)), left = (w) => (ask.known ? w.filter((a) => a.must && !ask.keys.includes(a.name)).map((a) => a.name) : []);
  if (ways.some((w) => !extra(w).length && !left(w).length)) return null;
  const w = ways.find((x) => !extra(x).length) ?? ways[0];
  return extra(w).length ? `it does not take ${extra(w).join(', ')}` : `it also needs ${left(w).join(', ')}`;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const live = liveFunctions(), dirs = process.argv.slice(2).length ? process.argv.slice(2) : [join(ROOT, 'src')];
  let n = 0, bad = 0;
  for (const dir of dirs) for (const f of files(dir, /\.(tsx?|dart)$/)) {
    const text = readFileSync(f, 'utf8'); if (!/rpc|p_[a-z]/.test(text)) continue;
    for (const a of f.endsWith('.dart') ? asksInDart(text) : asksInTs(text, f)) { n++; const no = wrong(a, live); if (no) { bad++; console.log(`FAIL ${relative(process.cwd(), f).replaceAll('\\', '/')}:${a.line}  ${a.name}: ${no}`); } }
  }
  console.log(bad ? `${bad} of ${n} questions to the database would be refused` : `ok   ${n} questions to the database, every one exists with those names`);
  process.exitCode = bad ? 1 : 0;
}
