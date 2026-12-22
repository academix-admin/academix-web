-- _quiz_01 PRECHECK: read-only. Run before the migration.
-- 1. The live functions must match the mirror (any false: stop, send back pg_get_functiondef).
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('submit_question_tracker(text,jsonb)', '8eeff674d0822bf739f765142169833a', '1d51acd7e4c5e5ffa855fa5bcaaddf61'),
  ('authorized_quiz_pool_questions(text,uuid)', '40fa3f61fa97abc14e4c842b2028cd98', '788dc724a14c594752dbf0120ac57902'),
  ('grade_pool_quiz(uuid)', '1227d7e492a9e55a08697fa8c30283b9', '9907672f76c9545cdf560c896054e3c4'),
  ('update_pool_status(uuid,text,boolean)', 'b475780927987af14667e159ed003248', '475decad715bc251e3ccd20a119056c2')
)
SELECT e.sig, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) AS live_md5,
       md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);

-- 2. Pools stuck past their step (what the sweeper would move on). Keep the output.
SELECT pools_id, pools_job, pools_status, pools_job_end_at,
       (SELECT count(*) FROM pools_members_table m WHERE m.pools_id = p.pools_id) AS members
FROM pools_table p
WHERE pools_job IN ('PoolJob.waiting', 'PoolJob.start_pool', 'PoolJob.pool_period')
  AND pools_status <> 'Pools.closed'
  AND pools_job_end_at::timestamptz < now() - interval '90 seconds'
ORDER BY pools_job_end_at DESC;

-- 3. Pools that went "in play" without starting (the start failed but the steps went on).
SELECT pools_id, pools_job, pools_status, pools_duration, pools_job_end_at
FROM pools_table
WHERE pools_job IN ('PoolJob.start_pool', 'PoolJob.pool_period') AND pools_status <> 'Pools.active';

-- 4. Is pg_cron there (for the sweeper, step 4 of the runbook)?
SELECT extname, extversion FROM pg_extension WHERE extname = 'pg_cron';

-- 5. Ties on right answers in finished pools, decided by the phone's time (for the record).
SELECT count(*) AS tied_rankings FROM (
  SELECT pools_id, pools_completed_question_tracker_size
  FROM pools_members_table
  WHERE pools_members_rank IS NOT NULL AND pools_completed_question_tracker_size > 0
  GROUP BY 1, 2 HAVING count(*) > 1) t;
