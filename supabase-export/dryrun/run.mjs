// Runs migrations against the local copy of the live schema (mirror-db.mjs), each one: applied, its .test.sql,
// rolled back, applied again. Several names build on each other in order.
//   node dryrun/run.mjs _launch_01_open_game _launch_02_notifications
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { mirrorDb, ROOT } from './mirror-db.mjs';

const names = process.argv.slice(2);
if (!names.length) { console.log('usage: node dryrun/run.mjs <migration> [...]'); process.exit(2); }
const file = (n, kind) => join(ROOT, 'schema', `${n}${kind}.sql`);
const read = (p) => readFileSync(p, 'utf8').replace(/\r/g, '');
let failed = 0;
const { db, missing } = await mirrorDb({ verbose: process.env.VERBOSE === '1' });
console.log(`mirror loaded (${missing} statements could not be: VERBOSE=1 lists them)`);
db.onNotice?.(() => {});
async function step(label, sql) {
  try { await db.exec(sql, { onNotice: (n) => { if (n.severity === 'WARNING') console.log('     warning:', n.message); } }); console.log('ok  ', label); return true; }
  catch (e) { failed++; console.log('FAIL', label, '=>', e.message, e.where ? `\n     ${String(e.where).split('\n')[0]}` : ''); try { await db.exec('ROLLBACK'); } catch { /* no open transaction */ } return false; }
}
await step('seed', read(join(ROOT, 'dryrun/seed.sql')));
for (const n of names) {
  if (!(await step(`${n} applied`, read(file(n, ''))))) continue;
  const test = file(n, '.test');
  if (existsSync(test)) await step(`${n} test`, `BEGIN;\n${read(test)}\nROLLBACK;`); else { failed++; console.log('FAIL', n, 'has no test'); }
  if (existsSync(file(n, '.rollback'))) { if (await step(`${n} rolled back`, read(file(n, '.rollback')))) await step(`${n} applied again`, read(file(n, ''))); } else { failed++; console.log('FAIL', n, 'has no rollback'); }
}
console.log(failed ? `${failed} failed` : 'ALL OK');
process.exit(failed ? 1 : 0);
