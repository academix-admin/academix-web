// Dry run of the route-by-id package in PGlite (Postgres in WebAssembly), on a stand-in schema:
// the Supabase roles and the helpers 02 calls, stubbed with their real signatures. Proves 02
// parses and applies, its post-assertions pass, it refuses a second run, 03 removes it, and 02
// applies again. It does NOT prove behaviour on real data: that is 04_db_tests.sql on live.
//   node dryrun.mjs   (uses the PGlite install in ../2026-12-15-earned-roles/dryrun)
import { PGlite } from "../2026-12-15-earned-roles/dryrun/node_modules/@electric-sql/pglite/dist/index.js";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const db = new PGlite();
let failures = 0;

async function step(label, sql, expectError = false) {
  try {
    await db.exec(sql);
    console.log(`${expectError ? "UNEXPECTED OK" : "OK   "} ${label}`);
    if (expectError) failures++;
  } catch (e) {
    console.log(`${expectError ? "OK (refused)" : "ERROR"} ${label}: ${e.message}`);
    if (!expectError) failures++;
    try { await db.exec("ROLLBACK"); } catch {}
  }
}

const stub = `
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE FUNCTION public.gate_check(p_feature text DEFAULT NULL, p_locale text DEFAULT NULL, p_user_id uuid DEFAULT NULL,
  p_country_override text DEFAULT NULL, p_ip inet DEFAULT NULL)
  RETURNS TABLE(users_id uuid, country text, gender text, age text) LANGUAGE sql AS $$ SELECT NULL::uuid, NULL, NULL, NULL $$;
CREATE FUNCTION public.translate(translations jsonb, requested_locale text, fallback_locales text[] DEFAULT ARRAY['en'])
  RETURNS TABLE(translation text) LANGUAGE sql AS $$ SELECT translations->>requested_locale $$;
CREATE FUNCTION public.decontrol(controls jsonb, requested_control text, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS TABLE(value boolean) LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public.build_control(controls jsonb, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS SETOF jsonb LANGUAGE sql AS $$ SELECT controls $$;
CREATE FUNCTION public.get_user_fields(p_user_id uuid, p_fields text[], p_locale text DEFAULT 'en',
  p_transform text[] DEFAULT NULL, p_translate text[] DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.fetch_general_content_check(p_owner_id uuid, p_viewer_id uuid, p_search text, p_checker_id uuid DEFAULT NULL,
  p_locale boolean DEFAULT NULL, p_country boolean DEFAULT NULL, p_gender boolean DEFAULT NULL, p_age boolean DEFAULT NULL,
  p_visible boolean DEFAULT false, p_approval text DEFAULT NULL) RETURNS boolean LANGUAGE sql AS $$ SELECT p_owner_id = p_viewer_id $$;
CREATE FUNCTION public.get_quiz_content_check(p_owner_id uuid, p_viewer_id uuid, p_search text, p_locale boolean DEFAULT NULL,
  p_country boolean DEFAULT NULL, p_gender boolean DEFAULT NULL, p_age boolean DEFAULT NULL, p_visible boolean DEFAULT false,
  p_approval text DEFAULT NULL) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public.get_quiz_available(p_owner_id uuid, topic_id uuid, p_locale text, p_country text, p_gender text, p_age text)
  RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public.get_pool_details(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_gender text, p_age text)
  RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
`;

await step("stand-in schema", stub);
const m = readFileSync(here("./02_migration.sql"), "utf8");
const r = readFileSync(here("./03_rollback.sql"), "utf8");
await step("02_migration.sql", m);
await step("02 again", m, true);
await step("03_rollback.sql", r);
await step("03 again", r, true);
await step("02 re-applied", m);
const left = await db.query(`SELECT count(*)::int n FROM pg_proc WHERE proname IN ('get_category_by_id','get_topic_by_id','get_quiz_topic_by_id')`);
console.log(`functions present after re-apply: ${left.rows[0].n} (want 3)`);
if (left.rows[0].n !== 3) failures++;
console.log(failures ? `${failures} FAILURE(S)` : "DRY RUN PASSED");
process.exit(failures ? 1 : 0);
