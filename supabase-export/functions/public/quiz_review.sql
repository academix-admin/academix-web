-- schema:   public
-- function: quiz_review(p_locale text, p_pool_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.quiz_review(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01 (5.4e rule 1): after a game is over, each member sees its questions in the order they
-- were asked, what they answered, the right answer, and the question's explanation and source.
-- Members only, and only once the pool is completed (nobody can read answers while play is open).
DECLARE v_user uuid := auth.uid(); v_pool pools_table;
BEGIN
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('status', 'Review.not_allowed');
  END IF;
  SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = p_pool_id AND m.users_id = v_user) THEN
    RETURN jsonb_build_object('status', 'Review.not_allowed');
  END IF;
  IF v_pool.pools_completed_at IS NULL OR btrim(v_pool.pools_completed_at) = '' THEN
    RETURN jsonb_build_object('status', 'Review.not_ready');
  END IF;
  RETURN jsonb_build_object(
    'status', 'Review.ready',
    -- _trust_02: what Academix paid you when a wrong answer in this game was taken out
    'corrections', COALESCE((SELECT jsonb_agg(jsonb_build_object('amount', cp.amount, 'old_rank', cp.old_rank, 'new_rank', cp.new_rank, 'at', cp.created_at))
                             FROM question_correction_pay_table cp WHERE cp.pools_id = p_pool_id AND cp.users_id = v_user AND cp.pay_status = 'paid'), '[]'::jsonb),
    'questions', COALESCE((
      SELECT jsonb_agg(x.item ORDER BY x.served_first, x.served_at, x.ord)
      FROM (
        SELECT (s.served_at IS NULL) AS served_first, s.served_at,
               md5(p_pool_id::text || v_user::text || pqt.pools_question_id::text) AS ord,
               jsonb_build_object(
                 'pools_question_id', pqt.pools_question_id,
                 'questions_id', qt.questions_id,
                 'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale)),
                 'questions_image', qt.questions_image,
                 'question_type_local_identity', qtt.question_type_local_identity,
                 'your_status', tr.question_tracker_question_status,
                 'your_text', (SELECT ott.option_tracker_identity FROM option_tracker_table ott
                               WHERE ott.question_tracker_id = tr.question_tracker_id AND ott.option_tracker_identity IS NOT NULL LIMIT 1),
                 'options', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                      'options_id', ot.options_id,
                      'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
                      'options_image', ot.options_image,
                      'options_min', ot.options_min,
                      'options_max', ot.options_max,
                      'options_unit', ot.options_unit,
                      'correct', ot.options_is_correct,
                      'chosen', EXISTS (SELECT 1 FROM option_tracker_table ott
                                        WHERE ott.question_tracker_id = tr.question_tracker_id AND ott.options_id = ot.options_id)
                    ) ORDER BY md5(p_pool_id::text || v_user::text || ot.options_id::text))
                    FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
                 'explanation', _question_explanation(qt.questions_id, p_locale),
                 -- _trust_02: you reported it; it was found wrong and taken out
                 'reported', EXISTS (SELECT 1 FROM answer_report_table ar WHERE ar.questions_id = qt.questions_id AND ar.users_id = v_user),
                 'pulled', qt.questions_pulled_at IS NOT NULL,
                 'source', NULLIF(btrim(COALESCE(qt.questions_source, '')), '')
               ) AS item
        FROM pools_question_table pqt
        JOIN questions_table qt ON qt.questions_id = pqt.questions_id
        LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
        LEFT JOIN pools_question_serve_table s ON s.pools_question_id = pqt.pools_question_id AND s.users_id = v_user
        LEFT JOIN question_tracker_table tr ON tr.pools_question_id = pqt.pools_question_id AND tr.users_id = v_user
        WHERE pqt.pools_id = p_pool_id
      ) x), '[]'::jsonb));
END;
$function$

