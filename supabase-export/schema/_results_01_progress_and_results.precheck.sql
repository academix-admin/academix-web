-- _results_01 PRECHECK: read-only. Run as ax_readonly (or any read role) BEFORE the migration.
-- 1. The live functions must match the mirror this migration was written against. Any row with
--    matches = false: STOP and send the live definition (pg_get_functiondef) back for a rebase.
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('get_user_engagement(text)', '29307a74bfd49c4b7fe4f10efabea296', 'cd068ca8b75594e88b7718c9fd4aadf4'),
  ('update_user_engagement_progress(uuid)', '42504aafaf89b650d759ac68e68cd12d', 'b37bf01be7808bbf8eb3670ca305d255'),
  ('get_user_daily_performance(text)', '5a4b0d0eb07250c330b7ae14ab4f625a', '77e35df9091cf8295bcceb19452f55eb'),
  ('complete_pool_quiz(uuid)', '02e065b26a3aa668c0d31cefa2fc4fe9', '7d8c354e1c3a9829ac624d20d6f179b7'),
  ('rank_pool_quiz(uuid)', '2380a685176541f2f56689f96b5bcbb7', '358d47a4531c0054f9aa437a0e669c39'),
  ('rank_pool_quiz()', '04e96d7308ab1abbe561c97344a72ed5', 'c5e9f4484a4ee31e71164eec3c827cb0')
)
SELECT e.sig,
       md5(pg_get_functiondef(p.oid)) AS live_md5,
       md5(pg_get_functiondef(p.oid)) IN (e.md5_a, e.md5_b) AS matches
FROM expected e
JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);

-- 2. Pools stuck before completion (rewarded, never completed): the 0-coin prize bug.
SELECT count(*) AS stuck_pools,
       count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM pools_members_table m
         WHERE m.pools_id = p.pools_id AND m.pools_members_paid_amount IS NULL AND COALESCE(m.pools_members_price, 0) = 0)) AS stuck_on_a_zero_prize
FROM pools_table p
WHERE p.pools_rewarded_at IS NOT NULL AND p.pools_completed_at IS NULL;

-- 3. Pools where someone who answered nothing was ranked above someone who answered and got as
--    many right (the tie-break flaw).
WITH att AS (
  SELECT m.pools_id, m.users_id, m.pools_members_rank AS rnk, m.pools_completed_question_tracker_size AS correct,
         (SELECT count(*) FROM question_tracker_table q JOIN pools_question_table pq ON pq.pools_question_id = q.pools_question_id
           WHERE pq.pools_id = m.pools_id AND q.users_id = m.users_id) AS attempted
  FROM pools_members_table m
  WHERE m.pools_members_rank IS NOT NULL
)
SELECT count(DISTINCT a.pools_id) AS pools_with_a_no_show_ahead
FROM att a JOIN att b ON b.pools_id = a.pools_id
WHERE a.correct = b.correct AND a.attempted = 0 AND b.attempted > 0 AND a.rnk < b.rnk;

-- 4. How far the stored progress is behind the quiz records (users with any finished quiz).
SELECT count(*) AS users,
       count(*) FILTER (WHERE COALESCE(u.user_engagement_progress_quiz_count, 0) <> r.quizzes) AS quiz_count_differs,
       count(*) FILTER (WHERE round(COALESCE(u.user_engagement_progress_points, 0)) <> round(r.points)) AS points_differ
FROM (
  SELECT m.users_id, count(*) AS quizzes, COALESCE(sum(m.pools_members_points), 0) AS points
  FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
  WHERE p.pools_completed_at IS NOT NULL GROUP BY m.users_id
) r LEFT JOIN user_engagement_progress_table u ON u.users_id = r.users_id;
