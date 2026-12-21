-- _results_02 PRECHECK: read-only. Run before the migration.
-- 1. The live functions must match the mirror (any false: stop, send back pg_get_functiondef).
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('gamify_pool_quiz(uuid,text)', 'b34f8e4219eb928930bc5e798632c641', '8b322f0b84faec5b1d3351cf05c3e258'),
  ('reward_pool_quiz(uuid)', '29847299bcff43ae7ef8addc47d853ef', '408b8a1b14cb966c3eb722dd1b9209d7'),
  ('update_user_mission_progress(uuid,jsonb)', '481112b354403a2a464bb38d58b9ad3f', 'd55789f3b8346d28312ee3151623a34d'),
  ('update_user_achievements_progress(uuid,jsonb)', '490c8626f09d8d15fd0a699bfc204506', 'd7834ee02d0926154222d425c8374baf')
)
SELECT e.sig, md5(pg_get_functiondef(p.oid)) AS live_md5,
       md5(pg_get_functiondef(p.oid)) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);

-- 2. Who runs gamify_pool_quiz: it must run as postgres or service_role (it now calls the internal
--    apply_* functions directly). A pg_cron job or a service-role caller is fine.
SELECT jobname, username, command FROM cron.job WHERE command ILIKE '%gamify_pool_quiz%' OR command ILIKE '%pool_quiz%';

-- 3. Pools gamified while their mission/achievement calls may have been lost (for the record).
SELECT count(*) AS gamified_pools FROM pools_table WHERE pools_gamified_at IS NOT NULL;
