-- _results_02 PRECHECK: read-only. Run before the migration.
-- 1. The live functions must match the mirror (any false: stop, send back pg_get_functiondef).
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('gamify_pool_quiz(uuid,text)', 'e9507f589483cc65dd96126aa925e6f0', 'a886de095104b3ea43a2e4af08bf37ed'),
  ('reward_pool_quiz(uuid)', 'bf75889c2c9053625aecaa95602b7ef7', '23b913df4d7ebd0adb5fe7f034b75795'),
  ('update_user_mission_progress(uuid,jsonb)', '97579714d93079d1f150d064a19460f7', '4ba54af3d7cfe37606239fca54fd2581'),
  ('update_user_achievements_progress(uuid,jsonb)', 'b0306936a11e011629390dcb0f8f91ba', 'c8e990594c76b6f385564389258c92ac')
)
SELECT e.sig, md5(pg_get_functiondef(p.oid)) AS live_md5,
       md5(pg_get_functiondef(p.oid)) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);

-- 2. Who runs gamify_pool_quiz: it must run as postgres or service_role (it now calls the internal
--    apply_* functions directly). A pg_cron job or a service-role caller is fine.
SELECT jobname, username, command FROM cron.job WHERE command ILIKE '%gamify_pool_quiz%' OR command ILIKE '%pool_quiz%';

-- 3. Pools gamified while their mission/achievement calls may have been lost (for the record).
SELECT count(*) AS gamified_pools FROM pools_table WHERE pools_gamified_at IS NOT NULL;
