-- schema:   public
-- function: _feed_roll()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_roll()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_n int;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('feed_roll')) THEN RETURN 0; END IF;
  CREATE TEMP TABLE IF NOT EXISTS _feed_batch (share_quiz_id uuid, share_question_id uuid, kind text, n int) ON COMMIT DELETE ROWS;
  TRUNCATE _feed_batch;
  WITH gone AS (DELETE FROM feed_event_table WHERE event_id IN (SELECT event_id FROM feed_event_table ORDER BY event_id LIMIT 20000) RETURNING *)
  INSERT INTO _feed_batch SELECT share_quiz_id, share_question_id, kind, sum(n) FROM gone GROUP BY 1, 2, 3;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  UPDATE share_question_table q SET feed_answers = feed_answers + b.a, feed_rights = feed_rights + b.r
    FROM (SELECT share_question_id, coalesce(sum(n) FILTER (WHERE kind = 'answer'), 0) a, coalesce(sum(n) FILTER (WHERE kind = 'right'), 0) r
            FROM _feed_batch WHERE share_question_id IS NOT NULL GROUP BY 1) b WHERE q.share_question_id = b.share_question_id;
  -- One write per quiz. Rates, not totals, pulled to the average while few have seen it: a small maker's good quiz beats a
  -- big one's dull quiz. Whole-quiz plays are counted afresh for the quizzes in the batch and any just played from a link.
  WITH b AS (
    SELECT share_quiz_id, coalesce(sum(n) FILTER (WHERE kind = 'show'), 0)::int s, coalesce(sum(n) FILTER (WHERE kind = 'answer'), 0)::int a,
           coalesce(sum(n) FILTER (WHERE kind = 'skip'), 0)::int k, coalesce(sum(n) FILTER (WHERE kind = 'like'), 0)::int l,
           coalesce(sum(n) FILTER (WHERE kind = 'save'), 0)::int v, coalesce(sum(n) FILTER (WHERE kind = 'share'), 0)::int h
      FROM (SELECT share_quiz_id, kind, n FROM _feed_batch
            UNION ALL SELECT share_quiz_id, 'play', 0 FROM share_attempt_table WHERE share_attempt_started > now() - interval '3 minutes'
            UNION ALL SELECT share_quiz_id, 'play', 0 FROM share_attempt_table WHERE share_attempt_done > now() - interval '3 minutes') e GROUP BY 1),
  x AS (
    SELECT f.share_quiz_id, f.shows + b.s AS shows, f.answers + b.a AS answers, f.skips + b.k AS skips, greatest(0, f.likes + b.l) AS likes,
           greatest(0, f.saves + b.v) AS saves, f.shares + b.h AS shares, coalesce(p.plays, 0)::int AS plays, coalesce(p.done, 0)::int AS done
      FROM b JOIN feed_quiz_table f USING (share_quiz_id)
      LEFT JOIN LATERAL (SELECT count(*) plays, count(a.share_attempt_done) done FROM share_attempt_table a WHERE a.share_quiz_id = f.share_quiz_id) p ON true)
  UPDATE feed_quiz_table f SET shows = x.shows, answers = x.answers, skips = x.skips, likes = x.likes, saves = x.saves, shares = x.shares, plays = x.plays, finishes = x.done,
         quality = round((3.0 * (x.answers + 6.0) / (x.shows + 10) + 10.0 * (x.shares + 0.3) / (x.shows + 10) + 5.0 * (x.likes + 0.8) / (x.shows + 10)
                        + 1.5 * (x.done + 3.0) / (x.plays + 5) - 2.0 * (x.skips + 1.0) / (x.shows + 10))::numeric, 3)
    FROM x WHERE f.share_quiz_id = x.share_quiz_id;
  RETURN v_n;
END $function$

