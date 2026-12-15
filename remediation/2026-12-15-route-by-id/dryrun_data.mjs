// Behaviour dry run: the real list functions (fetch_categories, fetch_topics,
// fetch_available_quizzes, get_active_quiz) and the real visibility checks
// (fetch_general_content_check, get_quiz_content_check, permission_checker), exactly as mirrored in
// supabase-export, on a small stand-in data set in PGlite. Then 02, then the real 04_db_tests.sql.
// translate/decontrol/build_control/get_user_fields/get_pool_details/get_quiz_available/gate_check
// are simplified stand-ins, used identically by the lists and the by-id functions.
//   node dryrun_data.mjs
import { PGlite } from "../2026-12-15-earned-roles/dryrun/node_modules/@electric-sql/pglite/dist/index.js";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const here = (p) => fileURLToPath(new URL(p, import.meta.url));
const MIRROR = here("../../supabase-export/functions/public/");
const mirror = (name) => {
  let s = readFileSync(MIRROR + name + ".sql", "utf8").replace(/\r\n/g, "\n");
  s = s.slice(s.indexOf("CREATE OR REPLACE FUNCTION"));
  const first = s.indexOf("$function$");
  const end = s.indexOf("$function$", first + 10) + "$function$".length;
  return s.slice(0, end) + ";\n";
};

const db = new PGlite();
let failures = 0;
async function step(label, sql) {
  try { const r = await db.exec(sql); console.log(`OK    ${label}`); return r; }
  catch (e) { console.log(`ERROR ${label}: ${e.message}`); failures++; try { await db.exec("ROLLBACK"); } catch {} return null; }
}

const schema = `
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA public, auth TO anon, authenticated, service_role;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;

CREATE TABLE roles_table (roles_id uuid PRIMARY KEY, roles_checker text);
CREATE TABLE language_table (language_id uuid PRIMARY KEY, language_code text);
CREATE TABLE country_table (country_id uuid PRIMARY KEY, country_two_iso_code text);
CREATE TABLE users_table (users_id uuid PRIMARY KEY, users_created_at text DEFAULT now(), users_active boolean DEFAULT true,
  roles_id uuid, language_id uuid, translation_language_id uuid, translation_language_verified boolean DEFAULT false,
  users_roles_access jsonb DEFAULT '{}', country_id uuid DEFAULT '60000000-0000-0000-0000-000000000001');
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
-- as live: no users_creator_id column (see README)
CREATE TABLE questions_table (questions_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), topics_id uuid, topic_category_id uuid);
CREATE TABLE pools_table (pools_id uuid PRIMARY KEY, topics_id uuid, pools_locale text, pools_status text, pools_job text);
CREATE TABLE pools_members_table (pools_id uuid, users_id uuid);
CREATE TABLE users_followers_table (users_id uuid, users_creator_id uuid);
CREATE TABLE personalized_table (users_id uuid, topics_id uuid);
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated, service_role;

-- simplified stand-ins (the same for lists and by-id functions)
CREATE FUNCTION public.gate_check(p_feature text DEFAULT NULL, p_locale text DEFAULT NULL, p_user_id uuid DEFAULT NULL,
  p_country_override text DEFAULT NULL, p_ip inet DEFAULT NULL)
  RETURNS TABLE(users_id uuid, country text, gender text, age text) LANGUAGE sql AS $$
  SELECT coalesce(p_user_id, auth.uid()), 'NG', 'x', '20' $$;
CREATE FUNCTION public.translate(translations jsonb, requested_locale text, fallback_locales text[] DEFAULT ARRAY['en'])
  RETURNS TABLE(translation text) LANGUAGE sql AS $$ SELECT translations->>requested_locale $$;
CREATE FUNCTION public.decontrol(controls jsonb, requested_control text, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS TABLE(value boolean) LANGUAGE sql AS $$ SELECT coalesce((controls->>'open')::boolean, true) $$;
CREATE FUNCTION public.build_control(controls jsonb, requested_locale text DEFAULT NULL,
  fallback_locales text[] DEFAULT ARRAY[]::text[], use_default boolean DEFAULT false)
  RETURNS SETOF jsonb LANGUAGE sql AS $$ SELECT controls $$;
CREATE FUNCTION public.get_user_fields(p_user_id uuid, p_fields text[], p_locale text DEFAULT 'en',
  p_transform text[] DEFAULT NULL, p_translate text[] DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('users_id', p_user_id) $$;
CREATE FUNCTION public.get_pool_details(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_gender text, p_age text)
  RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('pools_id', (SELECT pools_id FROM pools_table WHERE topics_id = p_topic_id LIMIT 1)) $$;
CREATE FUNCTION public.get_quiz_available(p_owner_id uuid, topic_id uuid, p_locale text, p_country text, p_gender text, p_age text)
  RETURNS boolean LANGUAGE sql AS $$
  SELECT NOT EXISTS (SELECT 1 FROM pools_table p JOIN pools_members_table m ON m.pools_id = p.pools_id
    WHERE p.topics_id = topic_id AND p.pools_status IN ('Pools.active','Pools.open') AND m.users_id = p_owner_id) $$;
`;

// Ids: O owns content, X is an unrelated student, R is the assigned reviewer, M is in a live pool.
const u = { O: "00000000-0000-0000-0000-0000000000a1", X: "00000000-0000-0000-0000-0000000000a2",
            R: "00000000-0000-0000-0000-0000000000a3", M: "00000000-0000-0000-0000-0000000000a4" };
const data = `
INSERT INTO roles_table VALUES ('10000000-0000-0000-0000-000000000001', 'Roles.student');
INSERT INTO language_table VALUES ('20000000-0000-0000-0000-000000000001', 'en');
INSERT INTO country_table VALUES ('60000000-0000-0000-0000-000000000001', 'ng');
INSERT INTO users_table (users_id, users_created_at, roles_id, language_id) VALUES
  ('${u.O}', '2026-01-01', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001'),
  ('${u.X}', '2026-01-02', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001'),
  ('${u.R}', '2026-01-03', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001'),
  ('${u.M}', '2026-01-04', '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001');
-- a recent category and an older private one, both O's; the second assigned to reviewer R
INSERT INTO topic_category_table VALUES
  ('30000000-0000-0000-0000-000000000001', '2026-12-10', now()::text, '{"en":"Physics"}', 'img', 's1', 's2',
   '{}', '{}', '{}', '{}', '{"en":"Approval.pending"}', '{"en":"${u.O}"}', NULL, false),
  ('30000000-0000-0000-0000-000000000002', '2026-01-10', '2026-01-11', '{"en":"Maths"}', NULL, 's3', 's4',
   '{}', '{}', '{}', '{}', '{"en":"Approval.pending"}', '{"en":"${u.O}"}', '{"en":"${u.R}"}', false);
INSERT INTO topic_settings_table VALUES
  ('30000000-0000-0000-0000-000000000001', NULL, false, true, now()::text, 'a', 'b'),
  ('30000000-0000-0000-0000-000000000002', NULL, false, false, '2026-01-11', 'c', 'd');
-- topics: T1 recent, approved and visible (also a public quiz); T2 the member's live-pool quiz
INSERT INTO topics_table VALUES
  ('40000000-0000-0000-0000-000000000001', '2026-12-10', now()::text, 't1', 't2', '{"en":"Motion"}',
   '30000000-0000-0000-0000-000000000001', '{}', '{}', '{}', '{}', true, 'img', '{"en":"Approval.approved"}',
   '{"en":"${u.O}"}', NULL),
  ('40000000-0000-0000-0000-000000000002', '2026-01-10', '2026-01-11', 't3', 't4', '{"en":"Algebra"}',
   '30000000-0000-0000-0000-000000000002', '{}', '{}', '{}', '{}', true, NULL, '{"en":"Approval.approved"}',
   '{"en":"${u.O}"}', '{"en":"${u.R}"}');
INSERT INTO topic_settings_table VALUES
  (NULL, '40000000-0000-0000-0000-000000000001', false, true, now()::text, 'e', 'f'),
  (NULL, '40000000-0000-0000-0000-000000000002', false, false, '2026-01-11', 'g', 'h');
INSERT INTO questions_table (topics_id, topic_category_id) VALUES
  ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001');
INSERT INTO pools_table VALUES ('50000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000002', 'en', 'Pools.active', 'PoolJob.waiting');
INSERT INTO pools_members_table VALUES ('50000000-0000-0000-0000-000000000002', '${u.M}');
`;

await step("stand-in schema", schema);
for (const f of ["permission_checker", "get_approval_checker", "fetch_general_content_check", "get_quiz_content_check",
                 "fetch_categories", "fetch_topics", "fetch_available_quizzes", "get_active_quiz"]) {
  await step(`mirror ${f}`, mirror(f));
}
await step("stand-in data", data);
await step("02_migration.sql", readFileSync(here("./02_migration.sql"), "utf8"));

// 04 ends in ROLLBACK; run its body without the final ROLLBACK so the report can be read first.
const tests = readFileSync(here("./04_db_tests.sql"), "utf8").replace(/ROLLBACK;\s*$/, "");
const res = await step("04_db_tests.sql", tests);
if (res) {
  for (const r of res) for (const row of r.rows ?? []) {
    if ("summary" in row) { console.log("    " + row.summary); if (!row.summary.startsWith("ALL")) failures++; }
    else if ("outcome" in row) console.log(`    ${row.outcome}  ${row.label}`);
  }
}
await db.exec("ROLLBACK");

// Cases 04 cannot reach on live without fixtures: the assigned reviewer and the live-pool member.
const as = async (sub, sql) => {
  await db.exec(`SELECT set_config('request.jwt.claim.sub', '${sub}', false); SET ROLE authenticated;`);
  try { return (await db.query(sql)).rows[0]?.v ?? null; } finally { await db.exec("RESET ROLE"); }
};
const check = (label, got, want) => {
  const ok = got === want; if (!ok) failures++;
  console.log(`    ${ok ? "PASS" : "FAIL"}  ${label} [want ${want}, got ${got}]`);
};
check("the assigned reviewer can open the category",
  await as(u.R, `SELECT public.get_category_by_id('en','30000000-0000-0000-0000-000000000002')->>'topic_category_id' v`),
  "30000000-0000-0000-0000-000000000002");
check("an unrelated student cannot open it",
  await as(u.X, `SELECT public.get_category_by_id('en','30000000-0000-0000-0000-000000000002')::text v`), null);
check("an unrelated student cannot open the pending topic's category either",
  await as(u.X, `SELECT public.get_topic_by_id('en','40000000-0000-0000-0000-000000000002')::text v`), null);
check("the live-pool member can open their active quiz",
  await as(u.M, `SELECT public.get_quiz_topic_by_id('en','40000000-0000-0000-0000-000000000002')->>'topics_id' v`),
  "40000000-0000-0000-0000-000000000002");
check("... and it equals get_active_quiz",
  await as(u.M, `SELECT (public.get_quiz_topic_by_id('en','40000000-0000-0000-0000-000000000002') = public.get_active_quiz(NULL,'en'))::text v`),
  "true");
check("an outsider can open the public quiz the explore list shows them",
  await as(u.X, `SELECT public.get_quiz_topic_by_id('en','40000000-0000-0000-0000-000000000001')->>'topics_id' v`),
  "40000000-0000-0000-0000-000000000001");
await db.exec(`UPDATE topics_table SET topics_visible = false WHERE topics_id = '40000000-0000-0000-0000-000000000001'`);
check("once hidden, the outsider cannot open that quiz",
  await as(u.X, `SELECT public.get_quiz_topic_by_id('en','40000000-0000-0000-0000-000000000001')::text v`), null);

console.log(failures ? `${failures} FAILURE(S)` : "BEHAVIOUR DRY RUN PASSED");
process.exit(failures ? 1 : 0);
