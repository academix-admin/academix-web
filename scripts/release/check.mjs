// The gate. Nothing is built for people until all of this passes; Vercel runs it before every build (vercel.json), so a failing
// test stops the release and the website people are using stays as it is.   npm run release:check
// The game is played on the database as it is live (the mirror). A screen that needs a change not live yet is refused: apply the change first.
// To try the two together on this machine: npm run release:check -- _quiz_09_nobody_answered
import { spawn } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../..'), node = process.execPath;
const pending = process.argv.slice(2); if (pending.length) console.log(`With changes that are not live yet: ${pending.join(', ')}`);
const JOBS = [
  ['words in both languages', ['scripts/release/words.mjs']],
  ['questions to the database', ['scripts/release/contracts.mjs']],
  ['rules', ['node_modules/vitest/vitest.mjs', 'run', '--reporter=dot', '--silent']],
  ['a whole paid game, every coin counted', ['supabase-export/dryrun/rehearse-game.mjs', ...pending]],
];
const run = ([name, args]) => new Promise((done) => {
  const from = Date.now(), p = spawn(node, args, { cwd: ROOT, env: process.env }); let out = '';
  p.stdout.on('data', (d) => { out += d; }); p.stderr.on('data', (d) => { out += d; });
  p.on('error', (e) => done({ name, ok: false, out: String(e), s: 0 }));
  p.on('close', (code) => done({ name, ok: code === 0, out, s: Math.round((Date.now() - from) / 1000) }));
});
const all = await Promise.all(JOBS.map(run));
for (const r of all) console.log(`${r.ok ? 'ok  ' : 'FAIL'} ${r.name} (${r.s} s)${r.ok ? '' : '\n' + r.out.split('\n').filter((l) => !l.includes('IndexedDB')).slice(-40).join('\n')}`);
const bad = all.filter((r) => !r.ok).length;
console.log(bad ? `\nNot released: ${bad} of ${all.length} did not pass.` : '\nAll pass. Building.');
process.exit(bad ? 1 : 0);
