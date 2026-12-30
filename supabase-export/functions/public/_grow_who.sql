-- schema:   public
-- function: _grow_who(p_play text, p_most integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._grow_who(p_play text, p_most integer)
 RETURNS TABLE(users_id uuid, facts jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH who AS (
    -- Three or more people played your quiz this week: send it to more.
    SELECT DISTINCT ON (q.share_quiz_owner) q.share_quiz_owner AS u, jsonb_build_object('code', q.share_quiz_code, 'title', q.share_quiz_title, 'n', x.n) AS f
      FROM (SELECT share_quiz_id, count(DISTINCT share_attempt_player) AS n FROM share_attempt_table WHERE share_attempt_done > now() - interval '7 days' GROUP BY 1 HAVING count(DISTINCT share_attempt_player) >= 3) x
      JOIN share_quiz_table q USING (share_quiz_id) WHERE p_play = 'share_again' AND q.share_quiz_status = 'open' ORDER BY q.share_quiz_owner, x.n DESC
  ), more AS (
    SELECT u, f FROM who
    -- Played three quizzes this month and never made one.
    UNION ALL SELECT a.share_attempt_player, '{}'::jsonb FROM share_attempt_table a WHERE p_play = 'make_one' AND NOT a.share_attempt_guest AND a.share_attempt_done > now() - interval '30 days'
       AND NOT EXISTS (SELECT 1 FROM share_quiz_table q WHERE q.share_quiz_owner = a.share_attempt_player) GROUP BY 1 HAVING count(*) >= 3
    -- Three different days in two weeks, and never asked before: how is it?
    UNION ALL SELECT s.users_id, '{}'::jsonb FROM feed_seen_table s WHERE p_play = 'how_is_it' AND s.answered_at > now() - interval '14 days'
       AND NOT EXISTS (SELECT 1 FROM grow_told_table t JOIN grow_run_table r USING (run_id) WHERE t.users_id = s.users_id AND r.play = 'how_is_it' AND r.state = 'sent') GROUP BY 1 HAVING count(DISTINCT s.answered_at::date) >= 3
  )
  SELECT m.u, m.f FROM more m JOIN users_table p ON p.users_id = m.u
   WHERE NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = m.u AND a.is_anonymous) AND NOT _is_examiner(m.u)
     AND NOT EXISTS (SELECT 1 FROM grow_told_table t JOIN grow_run_table r USING (run_id) WHERE t.users_id = m.u AND (r.state = 'waiting' OR (r.state = 'sent' AND r.decided_at > now() - interval '7 days')))
   ORDER BY random() LIMIT p_most $function$

