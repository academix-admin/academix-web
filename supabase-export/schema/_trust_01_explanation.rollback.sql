BEGIN;
CREATE OR REPLACE FUNCTION public.evaluate_question(p_question_id uuid, p_approval_checker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    time TEXT;
    sort TEXT;
    locale TEXT;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_error');
    END IF;

    -- Server-authoritative role gate: only a reviewer+ role may evaluate content.
    PERFORM public.assert_can_review(v_user_id);

    IF p_approval_checker NOT IN ('Approval.open', 'Approval.reserved', 'Approval.rejected', 'Approval.approved') THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    SELECT LOWER(lt.language_code) INTO locale FROM users_table ut
    LEFT JOIN language_table lt ON lt.language_id = ut.language_id
    WHERE ut.users_id = v_user_id;

    IF locale IS NULL THEN
       RETURN jsonb_build_object('status', NULL, 'code', 'approval_error');
    END IF;

    -- Guard: a reviewer can only approve/reject content that actually has a submission in their
    -- OWN locale — never blindly write an approval_status entry for a locale the content was never
    -- submitted in (that would create a phantom approval with no backing translation).
    IF NOT EXISTS (
        SELECT 1 FROM questions_table
        WHERE questions_id = p_question_id
          AND questions_identity ? locale
    ) THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    time := NOW()::TEXT;
    sort := tsid(time::timestamp);
    UPDATE questions_table
    SET
        approval_status = approval_status || jsonb_build_object(locale, p_approval_checker),
        questions_reviewed_by = COALESCE(questions_reviewed_by, '{}'::JSONB) || jsonb_build_object(locale, v_user_id),
        questions_updated_at = time,
        sort_updated_id = sort
    WHERE questions_id = p_question_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    RETURN jsonb_build_object('status', p_approval_checker, 'time', time, 'sort', sort, 'code', 'approval_updated');
EXCEPTION
    WHEN OTHERS THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_error', 'message', SQLERRM);
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_question_evaluation(p_question_id uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    result jsonb;
BEGIN
    SELECT jsonb_build_object(
        'questions_id',qt.questions_id,
        'questions_image',qt.questions_image,
        'topics_id',qt.topics_id,
        'approval_status', (SELECT translation FROM translate(qt.approval_status, p_locale)),
        'question_time_table', jsonb_build_object(
           'question_time_id',qtit.question_time_id,
          'question_time_value',qtit.question_time_value
        ),
        'question_type_table', jsonb_build_object(
            'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity,p_locale)),
            'question_type_id',qtt.question_type_id
        ),
        'options_table', (SELECT jsonb_agg(option) FROM get_option_evaluation(v_user_id, qt.questions_id, p_locale) AS option),
        'age_control', (SELECT jsonb_agg(control) FROM build_control(qt.age_control, p_locale) AS control),
        'country_control', (SELECT jsonb_agg(control) FROM build_control(qt.country_control, p_locale) AS control),
        'language_control', (SELECT jsonb_agg(control) FROM build_control(qt.language_control, p_locale) AS control),
        'gender_control', (SELECT jsonb_agg(control) FROM build_control(qt.gender_control, p_locale) AS control),
        'decision_translation',qt.questions_identity,
        'questions_identity', (SELECT translation FROM translate(qt.questions_identity, p_locale)) ,
        'users_table', get_user_fields((SELECT translation::uuid from translate(qt.questions_created_by, p_locale)) , ARRAY['users_id', 'users_names', 'users_username'])
    )
    INTO result
    FROM questions_table qt
    LEFT JOIN question_time_table qtit ON qt.question_time_id = qtit.question_time_id
    LEFT JOIN question_type_table qtt ON qt.question_type_id = qtt.question_type_id
    WHERE
        (
            (SELECT permission_checker((SELECT translation::uuid FROM translate(qt.questions_created_by,p_locale)), v_user_id)) = TRUE
            AND qt.questions_id = p_question_id
        );

    RETURN result;
END;
$function$;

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
    'answered', v_round.answered,
    'correct_count', v_round.correct,
    'total', cardinality(v_round.questions));
END;
$function$;

CREATE OR REPLACE FUNCTION public.practice_public_round(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_ids uuid[]; v_n int := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
BEGIN
  SELECT array_agg(s.id) INTO v_ids FROM (
    SELECT e AS id
    FROM _practice_eligible(NULL, p_topic_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    ORDER BY random() LIMIT v_n) s;
  IF COALESCE(cardinality(v_ids), 0) < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', COALESCE(cardinality(v_ids), 0), 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.ready',
    'total', cardinality(v_ids),
    'topic', _practice_topic_json(p_topic_id, p_locale),
    'questions', (
      SELECT jsonb_agg(
        _practice_question_json(q.id, p_locale, q.id::text)
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$;

DROP FUNCTION IF EXISTS public.quiz_review(text, uuid);
DROP FUNCTION IF EXISTS public.question_get_note(text, uuid);
DROP FUNCTION IF EXISTS public.question_set_note(text, uuid, text, text);
DROP FUNCTION IF EXISTS public._question_explanation(uuid, text);
-- The columns stay (writers' notes are kept); drop them by hand only if the notes are not wanted:
-- ALTER TABLE public.questions_table DROP COLUMN questions_explanation, DROP COLUMN questions_source;
COMMIT;
