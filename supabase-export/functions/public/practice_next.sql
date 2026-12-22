-- schema:   public
-- function: practice_next(p_locale text, p_round_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_next(p_locale text, p_round_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_row practice_answer_table; v_pos int; v_total int; v_limit numeric;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  v_total := cardinality(v_round.questions);

  UPDATE practice_answer_table pa
  SET answered_at = pa.served_at + make_interval(secs => COALESCE(qtit.question_time_value, 0)), correct = false
  FROM questions_table qt
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE pa.practice_round_id = p_round_id AND pa.answered_at IS NULL AND qt.questions_id = pa.questions_id
    AND clock_timestamp() > pa.served_at + make_interval(secs => COALESCE(qtit.question_time_value, 0) + 3);
  PERFORM _practice_recount(p_round_id);
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;

  IF v_round.finished_at IS NULL THEN
    SELECT * INTO v_row FROM practice_answer_table WHERE practice_round_id = p_round_id AND answered_at IS NULL ORDER BY position LIMIT 1;
    IF NOT FOUND THEN
      SELECT COALESCE(max(position), 0) + 1 INTO v_pos FROM practice_answer_table WHERE practice_round_id = p_round_id;
      IF v_pos <= v_total THEN
        INSERT INTO practice_answer_table (practice_round_id, position, questions_id)
        VALUES (p_round_id, v_pos, v_round.questions[v_pos])
        RETURNING * INTO v_row;
      END IF;
    END IF;
  END IF;

  IF v_row.position IS NULL THEN
    RETURN jsonb_build_object('status', 'Practice.done', 'answered', v_round.answered, 'correct', v_round.correct, 'total', v_total);
  END IF;
  SELECT qtit.question_time_value INTO v_limit
  FROM questions_table qt LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE qt.questions_id = v_row.questions_id;
  RETURN jsonb_build_object(
    'status', 'Question.served',
    'position', v_row.position,
    'total', v_total,
    'answered', v_round.answered,
    'correct', v_round.correct,
    'time_left_ms', GREATEST(0, (COALESCE(v_limit, 0) * 1000)::int - (EXTRACT(EPOCH FROM (clock_timestamp() - v_row.served_at)) * 1000)::int),
    'question', _practice_question_json(v_row.questions_id, p_locale, p_round_id::text));
END;
$function$

