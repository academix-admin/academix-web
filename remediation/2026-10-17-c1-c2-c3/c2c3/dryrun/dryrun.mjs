// Dry run of the C2/C3 package on a stand-in schema in PGlite (Postgres in WebAssembly).
// Proves the SQL runs and the tests detect the holes; it is NOT the real-schema test (TESTING.md).
//   cd dryrun && npm install && python build_stub.py stub.sql && node dryrun.mjs
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const PKG = fileURLToPath(new URL("../", import.meta.url));
const read = (p) => readFileSync(p, "utf8");
const db = new PGlite();

async function step(label, sql) {
  try {
    const res = await db.exec(sql);
    console.log(`OK    ${label}`);
    return res;
  } catch (e) {
    console.log(`ERROR ${label}: ${e.message}`);
    try { await db.exec("ROLLBACK"); } catch {}
    return null;
  }
}
const printTests = (res) => {
  if (!res) return;
  for (const r of res) for (const row of r.rows ?? [])
    if ("outcome" in row || "summary" in row) console.log("   ", row.summary ?? `${row.outcome}  ${row.label}`);
};
const state = async (label) => {
  const r = await db.query(`
    select has_table_privilege('anon','public.redirect_consume_table','SELECT') anon_read_consume,
           has_function_privilege('authenticated','public.update_user_payment(text,numeric,text,text,text,text,text,numeric)','EXECUTE') auth_exec_uup,
           (select prosecdef from pg_proc where oid='public.create_redirect_consumer(text,text)'::regprocedure) create_definer,
           (select md5(prosrc) from pg_proc where oid='public.update_user_payment(text,numeric,text,text,text,text,text,numeric)'::regprocedure) uup_md5`);
  console.log(`      state ${label}:`, JSON.stringify(r.rows[0]));
};

await step("stub schema", read(new URL("./stub.sql", import.meta.url)));
await state("before");
printTests(await step("04 tests BEFORE migration (expect FAILs: proves the tests detect the holes)", read(PKG + "04_db_tests.sql")));
await step("02 migration", read(PKG + "02_migration.sql"));
await state("after 02");
printTests(await step("04 tests AFTER migration (expect all PASS)", read(PKG + "04_db_tests.sql")));
await step("02 migration again (expect refusal by the pre-assertions)", read(PKG + "02_migration.sql"));
await step("03 rollback", read(PKG + "03_rollback.sql"));
await state("after 03");
await step("02 migration re-applied after rollback", read(PKG + "02_migration.sql"));
await state("after re-apply");
printTests(await step("04 tests after re-apply", read(PKG + "04_db_tests.sql")));
