-- schema:   public
-- function: _count_roll(p_force boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._count_roll(p_force boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- One pass over the bank, in the background, only when questions, follows or answers changed since the last one.
DECLARE v_seen text;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('count_roll')) THEN RETURN 'busy'; END IF;
  SELECT string_agg(relname || (n_tup_ins + n_tup_upd + n_tup_del), ',' ORDER BY relname) INTO v_seen FROM pg_stat_user_tables
   WHERE schemaname = 'public' AND relname IN ('questions_table', 'users_followers_table', 'question_tracker_table');
  IF NOT p_force AND v_seen IS NOT DISTINCT FROM (SELECT seen FROM count_roll_table) THEN RETURN 'nothing new'; END IF;

  INSERT INTO topic_count_table AS k (topics_id, n, good, practice)
  SELECT q.topics_id, count(*), count(*) FILTER (WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")'),
         count(*) FILTER (WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")' AND q.questions_bank = 'practice')
    FROM questions_table q JOIN topics_table t USING (topics_id) GROUP BY 1
  ON CONFLICT (topics_id) DO UPDATE SET n = EXCLUDED.n, good = EXCLUDED.good, practice = EXCLUDED.practice
    WHERE (k.n, k.good, k.practice) IS DISTINCT FROM (EXCLUDED.n, EXCLUDED.good, EXCLUDED.practice);
  DELETE FROM topic_count_table k WHERE NOT EXISTS (SELECT 1 FROM questions_table q WHERE q.topics_id = k.topics_id);

  WITH a AS (SELECT c.value AS id, count(DISTINCT q.questions_id) AS n FROM questions_table q CROSS JOIN LATERAL jsonb_each_text(q.questions_created_by) c
              WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")' GROUP BY 1),
       f AS (SELECT users_creator_id::text AS id, count(*) AS n FROM users_followers_table GROUP BY 1)
  INSERT INTO maker_count_table AS m (users_id, approved, followers)
  SELECT u.users_id, coalesce(a.n, 0), coalesce(f.n, 0) FROM a FULL JOIN f USING (id) JOIN users_table u ON u.users_id::text = id
  ON CONFLICT (users_id) DO UPDATE SET approved = EXCLUDED.approved, followers = EXCLUDED.followers
    WHERE (m.approved, m.followers) IS DISTINCT FROM (EXCLUDED.approved, EXCLUDED.followers);
  UPDATE maker_count_table m SET approved = 0 WHERE approved > 0 AND NOT EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_created_by @? format('$.* ? (@ == %s)', to_json(m.users_id::text))::jsonpath);

  -- Times their questions were answered: only the badge at 100 reads it, so counting stops there, and a maker who has it is never counted again.
  UPDATE maker_count_table m SET plays = x.n FROM (
    SELECT m2.users_id, (SELECT count(*) FROM (SELECT 1 FROM questions_table q JOIN pools_question_table p ON p.questions_id = q.questions_id
        JOIN question_tracker_table t ON t.pools_question_id = p.pools_question_id
        WHERE q.questions_created_by @? format('$.* ? (@ == %s)', to_json(m2.users_id::text))::jsonpath LIMIT 100) l) AS n
      FROM maker_count_table m2 WHERE m2.plays < 100 AND m2.approved > 0) x
   WHERE x.users_id = m.users_id AND x.n <> m.plays;

  UPDATE count_roll_table SET seen = v_seen, rolled_at = now();
  RETURN 'counted';
END $function$

