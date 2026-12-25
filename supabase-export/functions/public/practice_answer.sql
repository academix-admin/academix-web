-- schema:   public
-- function: practice_answer(p_locale text, p_round_id uuid, p_position integer, p_options jsonb, p_signals jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_answer(p_locale text, p_round_id uuid, p_position integer, p_options jsonb, p_signals jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_row practice_answer_table; v_limit numeric; v_type text;
        v_late boolean; v_ok boolean; v_at timestamptz;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND OR v_round.finished_at IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  SELECT * INTO v_row FROM practice_answer_table WHERE practice_round_id = p_round_id AND position = p_position FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_served');
  END IF;
  IF v_row.answered_at IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'Practice.already', 'correct', v_row.correct);
  END IF;
  SELECT qtit.question_time_value, qtt.question_type_local_identity INTO v_limit, v_type
  FROM questions_table qt
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  WHERE qt.questions_id = v_row.questions_id;
  v_at := clock_timestamp();
  v_late := v_at > v_row.served_at + make_interval(secs => COALESCE(v_limit, 0) + 3);
  v_ok := NOT v_late AND _practice_grade(v_row.questions_id, p_locale, p_options);
  UPDATE practice_answer_table
  SET answered_at = LEAST(v_at, v_row.served_at + make_interval(secs => COALESCE(v_limit, 0))),
      correct = v_ok, chosen = p_options, signals = p_signals
  WHERE practice_round_id = p_round_id AND position = p_position;
  PERFORM _practice_recount(p_round_id);
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;
  RETURN jsonb_build_object(
    'status', 'Practice.answered',
    'correct', v_ok,
    'late', v_late,
    'time_ms', LEAST((EXTRACT(EPOCH FROM (v_at - v_row.served_at)) * 1000)::bigint, (COALESCE(v_limit, 0) * 1000)::bigint),
    'correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = v_row.questions_id AND ot.options_is_correct), '[]'::jsonb),
    'correct_text', CASE WHEN v_type IN ('QuestionType.slider', 'QuestionType.fill_gap') THEN
        (SELECT (SELECT translation FROM translate(ot.options_identity, p_locale)) FROM options_table ot
         WHERE ot.questions_id = v_row.questions_id AND ot.options_is_correct LIMIT 1) END,
    'explanation', _question_explanation(v_row.questions_id, p_locale),
    'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = v_row.questions_id),
    'answered', v_round.answered,
    'correct_count', v_round.correct,
    'total', cardinality(v_round.questions));
END;
$function$

