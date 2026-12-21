-- _results_01 PRECHECK: read-only. Run as ax_readonly (or any read role) BEFORE the migration.
-- 1. The live functions must match the mirror this migration was written against. Any row with
--    matches = false: STOP and send the live definition (pg_get_functiondef) back for a rebase.
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('get_user_engagement(text)', '44ddf75084afbfe7d731564ef966bf5a', 'd965cf20132ff7dd2f649a532f0775c8'),
  ('update_user_engagement_progress(uuid)', '3f01e4c99a3bf2e1fbee6abdbba48a91', '73b2fef5f9e3ef160f4a09815289da7f'),
  ('get_user_daily_performance(text)', '7628befee22903110579ddb67ed7e43c', '84e13f85691e99b67bf09f89d67975c4'),
  ('complete_pool_quiz(uuid)', '366f2fe2a0f7a4aacef54a53ec7d6976', '9d869788ba92f641117e33b42ccd2502'),
  ('rank_pool_quiz(uuid)', 'af5accfdc4be58b23a8e77048318114a', '8eaa8fcfe0f5a2cc1608a58a4f3253f0'),
  ('rank_pool_quiz()', '16cc4ed17cd0c48e8e9c5aae5096cec5', 'b0713743309eb2fc05c27eca899770d6')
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
