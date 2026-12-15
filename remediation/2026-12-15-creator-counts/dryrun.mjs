// Dry run of the creator-counts package in PGlite (Postgres in WebAssembly).
// Loads the four functions exactly as they are live (original/), the real visibility checks as
// mirrored in supabase-export, simplified stand-ins for translate/decontrol/build_control/
// get_user_fields/gate_check, and a data set where someone other than the owner made a topic and a
// question inside the owner's category. Then: the old counts are shown wrong, 02 applies, the
// counts are right from both people's side, each by-id row equals its list row, 02 refuses a second
// run, 03 restores the exact originals, 03 refuses a second run, and 02 applies again.
//   node dryrun.mjs   (uses the PGlite install in ../2026-12-15-earned-roles/dryrun)
import { PGlite } from "../2026-12-15-earned-roles/dryrun/node_modules/@electric-sql/pglite/dist/index.js";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const MIRROR = here("../../supabase-export/functions/public/");
const mirror = (name) => {
  let s = readFileSync(MIRROR + name + ".sql", "utf8").replace(/\r\n/g, "\n");
  s = s.slice(s.indexOf("CREATE OR REPLACE FUNCTION"));
  const first = s.indexOf("$function$");
  return s.slice(0, s.indexOf("$function$", first + 10) + 10) + ";\n";
};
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
const check = (label, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failures++;
  console.log(`    ${ok ? "PASS" : "FAIL"}  ${label} [want ${JSON.stringify(want)}, got ${JSON.stringify(got)}]`);
};
async function as(sub, sql) {
  await db.exec(`SELECT set_config('request.jwt.claim.sub', '${sub}', false); SET ROLE authenticated;`);
  try { return (await db.query(sql)).rows[0]?.v ?? null; } finally { await db.exec("RESET ROLE"); }
}

const u = { O: "00000000-0000-0000-0000-0000000000a1", X: "00000000-0000-0000-0000-0000000000a2" };
const C = "30000000-0000-0000-0000-000000000001", OTHER_C = "30000000-0000-0000-0000-000000000009";
const T1 = "40000000-0000-0000-0000-000000000001", T2 = "40000000-0000-0000-0000-000000000002";

await step("stand-in schema", `
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth; CREATE SCHEMA extensions; CREATE SCHEMA personal;
GRANT USAGE ON SCHEMA public, auth, extensions, personal TO anon, authenticated, service_role;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE TABLE roles_table (roles_id uuid PRIMARY KEY, roles_checker text);
CREATE TABLE language_table (language_id uuid PRIMARY KEY, language_code text);
CREATE TABLE users_table (users_id uuid PRIMARY KEY, roles_id uuid, language_id uuid, translation_language_id uuid,
  translation_language_verified boolean DEFAULT false, users_roles_access jsonb DEFAULT '{}');
CREATE TABLE topic_category_table (topic_category_id uuid PRIMARY KEY, topic_category_created_at text, topic_category_updated_at text,
  topic_category_identity jsonb, topic_category_image text, sort_created_id text, sort_updated_id text,
  language_control jsonb, country_control jsonb, gender_control jsonb, age_control jsonb, approval_status jsonb,
  topic_category_created_by jsonb, topic_category_reviewed_by jsonb, topic_category_visible boolean);
CREATE TABLE topics_table (topics_id uuid PRIMARY KEY, topics_created_at text, topics_updated_at text, sort_created_id text,
  sort_updated_id text, topics_identity jsonb, topic_category_id uuid, age_control jsonb, country_control jsonb,
  language_control jsonb, gender_control jsonb, topics_visible boolean, topics_image text, approval_status jsonb,
  topics_created_by jsonb, topics_reviewed_by jsonb);
CREATE TABLE topic_settings_table (topic_category_id uuid, topics_id uuid, topic_is_favourite boolean, topic_is_recent boolean,
  topic_settings_updated_at text, sort_created_id text, sort_updated_id text);
-- as live: the creator is the questions_created_by map; there is no users_creator_id column
CREATE TABLE questions_table (questions_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), topics_id uuid, topic_category_id uuid,
  questions_created_by jsonb);
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated, service_role;
CREATE FUNCTION public.gate_check(p_feature text DEFAULT NULL, p_locale text DEFAULT NULL, p_user_id uuid DEFAULT NULL,
  p_country_override text DEFAULT NULL, p_ip inet DEFAULT NULL)
  RETURNS TABLE(users_id uuid, country text, gender text, age text) LANGUAGE sql AS $$ SELECT coalesce(p_user_id, auth.uid()), 'ng', 'x', '20' $$;
CREATE FUNCTION public.translate(translations jsonb, requested_locale text, fallback_locales text[] DEFAULT ARRAY['en'])
  RETURNS TABLE(translation text) LANGUAGE sql AS $$ SELECT coalesce(translations->>requested_locale, translations->>'en') $$;
CREATE FUNCTION public.decontrol(controls jsonb, requested_control text, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS TABLE(value boolean) LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION public.build_control(controls jsonb, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS SETOF jsonb LANGUAGE sql AS $$ SELECT controls $$;
CREATE FUNCTION public.get_user_fields(p_user_id uuid, p_fields text[], p_locale text DEFAULT 'en',
  p_transform text[] DEFAULT NULL, p_translate text[] DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('users_id', p_user_id) $$;
`);
for (const f of ["permission_checker", "get_approval_checker", "fetch_general_content_check"]) await step(`mirror ${f}`, mirror(f));
for (const f of ["fetch_categories", "fetch_topics", "get_category_by_id", "get_topic_by_id"])
  await step(`live original ${f}`, readFileSync(here(`./original/${f}.sql`), "utf8"));

// grants as live (01's ACL readout): the by-id functions are signed-in only; fetch_categories too.
await step("grants as live", `
REVOKE ALL ON FUNCTION public.get_category_by_id(text, uuid), public.get_topic_by_id(text, uuid),
  public.fetch_categories(text, text, integer, jsonb, text, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_category_by_id(text, uuid), public.get_topic_by_id(text, uuid),
  public.fetch_categories(text, text, integer, jsonb, text, text) TO authenticated, service_role;
`);

const by = (id) => `{"en":"${id}","fr":"${id}"}`;
await step("data", `
INSERT INTO roles_table VALUES ('10000000-0000-0000-0000-000000000001', 'Roles.student');
INSERT INTO language_table VALUES ('20000000-0000-0000-0000-000000000001', 'en');
-- O lets students view O's content, so X sees O's category in X's 'creator' tab
INSERT INTO users_table (users_id, roles_id, language_id, users_roles_access) VALUES
  ('${u.O}', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', '{"roles":{"Roles.student":{"view":true}}}'),
  ('${u.X}', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001', '{}');
INSERT INTO topic_category_table VALUES
  ('${C}', '2026-01-01', '2026-01-02', '{"en":"Physics"}', NULL, 's1', 's2', '{}', '{}', '{}', '{}', '{"en":"Approval.approved"}', '${by(u.O)}', NULL, true),
  ('${OTHER_C}', '2026-01-01', '2026-01-02', '{"en":"Other"}', NULL, 's3', 's4', '{}', '{}', '{}', '{}', '{"en":"Approval.approved"}', '${by(u.O)}', NULL, true);
INSERT INTO topic_settings_table VALUES ('${C}', NULL, false, false, '2026-01-02', 'a', 'b');
-- T1 is O's, T2 is X's, both in O's category C
INSERT INTO topics_table VALUES
  ('${T1}', '2026-01-01', '2026-01-02', 't1', 't2', '{"en":"Motion"}', '${C}', '{}', '{}', '{}', '{}', true, NULL, '{"en":"Approval.approved"}', '${by(u.O)}', NULL),
  ('${T2}', '2026-01-01', '2026-01-02', 't3', 't4', '{"en":"Waves"}', '${C}', '{}', '{}', '{}', '{}', true, NULL, '{"en":"Approval.approved"}', '${by(u.X)}', NULL);
INSERT INTO topic_settings_table VALUES (NULL, '${T1}', false, false, '2026-01-02', 'e', 'f');
-- O: two questions in T1, plus one old question whose topic_category_id disagrees with its topic's;
-- X: one question in T2, and one in O's T1
INSERT INTO questions_table (topics_id, topic_category_id, questions_created_by) VALUES
  ('${T1}', '${C}', '${by(u.O)}'), ('${T1}', '${C}', '${by(u.O)}'), ('${T1}', '${OTHER_C}', '${by(u.O)}'),
  ('${T2}', '${C}', '${by(u.X)}'), ('${T1}', '${C}', '${by(u.X)}');
`);

const counts = async (who, fn) => as(who, fn);
const catRow = (who) => counts(who, `SELECT public.get_category_by_id('en','${C}') v`);
const topRow = (who, t) => counts(who, `SELECT public.get_topic_by_id('en','${t}') v`);
const pick = (r, ...k) => (r ? Object.fromEntries(k.map((x) => [x, r[x]])) : null);

console.log("\nBefore 02 (the live behaviour):");
check("O's category: O is credited with X's topic and questions",
  pick(await catRow(u.O), "user_created_topic", "user_created_question"), { user_created_topic: 2, user_created_question: 4 });
check("O's category: X, who made a topic and two questions in it, gets 0",
  pick(await catRow(u.X), "user_created_topic", "user_created_question"), { user_created_topic: 0, user_created_question: 0 });

const mig = readFileSync(here("./02_migration.sql"), "utf8");
const rb = readFileSync(here("./03_rollback.sql"), "utf8");
await step("02_migration.sql", mig);

console.log("\nAfter 02:");
check("O's category, as O: 1 topic, 3 questions (the old mis-filed one counted through its topic)",
  pick(await catRow(u.O), "user_created_topic", "user_created_question"), { user_created_topic: 1, user_created_question: 3 });
check("O's category, as X: 1 topic, 2 questions",
  pick(await catRow(u.X), "user_created_topic", "user_created_question"), { user_created_topic: 1, user_created_question: 2 });
check("T1, as O: 3 questions", pick(await topRow(u.O, T1), "user_created_question", "general_questions"), { user_created_question: 3, general_questions: 4 });
check("T1, as X: 1 question", pick(await topRow(u.X, T1), "user_created_question", "general_questions"), { user_created_question: 1, general_questions: 4 });
check("T2, as X: 1 question", pick(await topRow(u.X, T2), "user_created_question", "general_questions"), { user_created_question: 1, general_questions: 1 });

console.log("\nThe by-id rows still equal the list rows:");
const listCat = async (who, tab) => counts(who, `SELECT (SELECT x FROM public.fetch_categories('en', '${tab}', 100, '{}'::jsonb) x WHERE x->>'topic_category_id' = '${C}') v`);
const listTop = async (who, tab, t) => counts(who, `SELECT (SELECT x FROM public.fetch_topics('en', 100, '{}'::jsonb, '${tab}', '${C}') x WHERE x->>'topics_id' = '${t}') v`);
const eq = (a, b) => (a && b ? JSON.stringify(a) === JSON.stringify(Object.fromEntries(Object.keys(a).map((k) => [k, b[k]]))) : false);
check("category: O's private tab row = get_category_by_id as O", eq(await listCat(u.O, "private"), await catRow(u.O)), true);
check("category: X's creator tab row = get_category_by_id as X", eq(await listCat(u.X, "creator"), await catRow(u.X)), true);
check("topic T1: O's private tab row = get_topic_by_id as O", eq(await listTop(u.O, "private", T1), await topRow(u.O, T1)), true);
check("topic T1: X's creator tab row = get_topic_by_id as X", eq(await listTop(u.X, "creator", T1), await topRow(u.X, T1)), true);

const md5s = async () => (await db.query(`SELECT string_agg(proname || '=' || md5(prosrc), ' ' ORDER BY proname) v FROM pg_proc
  WHERE proname IN ('fetch_categories','fetch_topics','get_category_by_id','get_topic_by_id')`)).rows[0].v;
const cfg = async () => (await db.query(`SELECT string_agg(proname || '=' || coalesce(array_to_string(proconfig, ';'), 'none'), ' ' ORDER BY proname) v
  FROM pg_proc WHERE proname IN ('get_category_by_id','get_topic_by_id')`)).rows[0].v;
console.log("\nRe-run and rollback:");
const afterMd5 = await md5s();
await step("02 again", mig, true);
await step("03_rollback.sql", rb);
check("03 restores the by-id functions' original (empty) search_path", await cfg(), "get_category_by_id=none get_topic_by_id=none");
check("03 restores the old counts", pick(await catRow(u.X), "user_created_topic", "user_created_question"), { user_created_topic: 0, user_created_question: 0 });
await step("03 again", rb, true);
await step("02 re-applied", mig);
check("02 re-applied gives the same functions", await md5s(), afterMd5);

console.log(failures ? `\n${failures} FAILURE(S)` : "\nDRY RUN PASSED");
process.exit(failures ? 1 : 0);
