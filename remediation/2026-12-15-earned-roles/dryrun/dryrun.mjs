// Dry run of the earned-roles package on a stand-in schema in PGlite (Postgres in WebAssembly).
// Proves the SQL runs, the tests pass after 02, 02 refuses to run twice, and 03 restores the
// mirrored functions. It is NOT the real-schema test (README.md).
//   cd dryrun && npm install && python build_stub.py stub.sql && python build_rollback.py && node dryrun.mjs
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const PKG = fileURLToPath(new URL("../", import.meta.url));
const read = (p) => readFileSync(p, "utf8");
const db = new PGlite();
let failures = 0;

async function step(label, sql, { expectError = false } = {}) {
  try {
    const res = await db.exec(sql);
    console.log(`${expectError ? "UNEXPECTED OK" : "OK   "} ${label}`);
    if (expectError) failures++;
    return res;
  } catch (e) {
    console.log(`${expectError ? "OK (refused)" : "ERROR"} ${label}: ${e.message}`);
    if (!expectError) failures++;
    try { await db.exec("ROLLBACK"); } catch {}
    return null;
  }
}
const printTests = (res, { mustPass }) => {
  if (!res) return;
  for (const r of res) for (const row of r.rows ?? []) {
    if ("summary" in row) {
      console.log("    " + row.summary);
      if (mustPass && !row.summary.startsWith("ALL")) failures++;
    } else if ("outcome" in row && (mustPass ? row.outcome !== "PASS" : false)) {
      console.log(`    ${row.outcome}  ${row.label}`);
    }
  }
};
const state = async (label) => {
  const r = await db.query(`
    select (select md5(prosrc) from pg_proc where oid='public.fetch_roles(text)'::regprocedure) fetch_roles,
           (select md5(prosrc) from pg_proc where oid='public.fetch_user_activation_status(uuid)'::regprocedure) activation,
           (select md5(prosrc) from pg_proc where oid='public.check_role_verification(uuid,uuid)'::regprocedure) verification,
           (select features_active from features_table where features_checker='Features.buy_in') buy_in,
           (select proconfig::text from pg_proc where oid='public.fetch_roles(text)'::regprocedure) fr_cfg,
           (select proconfig::text from pg_proc where oid='public.check_role_verification(uuid,uuid)'::regprocedure) crv_cfg,
           to_regclass('public.role_requirements') is not null applied`);
  console.log(`      state ${label}:`, JSON.stringify(r.rows[0]));
};

await step("stub schema", read(new URL("./stub.sql", import.meta.url)));
await state("before");
await step("04 tests BEFORE migration (expect refusal: the objects do not exist yet)", read(PKG + "04_db_tests.sql"), { expectError: true });
await step("02 migration", read(PKG + "02_migration.sql"));
await state("after 02");
printTests(await step("04 tests AFTER migration (expect all PASS)", read(PKG + "04_db_tests.sql")), { mustPass: true });
await step("02 migration again (expect refusal)", read(PKG + "02_migration.sql"), { expectError: true });
await step("03 rollback", read(PKG + "03_rollback.sql"));
await state("after 03");
await step("03 rollback again (expect refusal)", read(PKG + "03_rollback.sql"), { expectError: true });
await step("02 migration re-applied after rollback", read(PKG + "02_migration.sql"));
await state("after re-apply");
printTests(await step("04 tests after re-apply", read(PKG + "04_db_tests.sql")), { mustPass: true });
console.log(failures === 0 ? "\nDRY RUN: everything as expected" : `\nDRY RUN: ${failures} unexpected result(s)`);
process.exit(failures === 0 ? 0 : 1);
