-- _trust_01 TEST (dry run).
BEGIN;
ALTER TABLE public.questions_table
  ADD COLUMN IF NOT EXISTS questions_explanation jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS questions_source text;
COMMENT ON COLUMN public.questions_table.questions_explanation IS '5.4e rule 1: one line per language ({"en": "..."}) on why the answer is right; shown after the quiz';
COMMENT ON COLUMN public.questions_table.questions_source IS '5.4e rule 1: where the answer comes from (a link, or a book and page)';

CREATE OR REPLACE FUNCTION public._question_explanation(p_question uuid, p_locale text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_01: the explanation in the player's language, else English, else none.
  SELECT NULLIF(btrim(COALESCE(qt.questions_explanation->>p_locale, qt.questions_explanation->>'en', '')), '')
  FROM questions_table qt WHERE qt.questions_id = p_question
$function$;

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

    -- _trust_01 (5.4e rule 1): approval needs a source and an explanation in the reviewer's language.
    IF p_approval_checker = 'Approval.approved' AND NOT EXISTS (
        SELECT 1 FROM questions_table
        WHERE questions_id = p_question_id
          AND length(btrim(COALESCE(questions_explanation->>locale, ''))) > 0
          AND length(btrim(COALESCE(questions_source, ''))) > 0
    ) THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure', 'reason', 'needs_note');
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
        -- _trust_01: what the reviewer checks the answer against (this language only, no fallback)
        'questions_explanation', NULLIF(btrim(COALESCE(qt.questions_explanation->>p_locale, '')), ''),
        'questions_source', NULLIF(btrim(COALESCE(qt.questions_source, '')), ''),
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
    'explanation', _question_explanation(v_row.questions_id, p_locale),
    'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = v_row.questions_id),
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
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb),
                              'explanation', _question_explanation(q.id, p_locale),
                              'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = q.id))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$;

CREATE OR REPLACE FUNCTION public.question_set_note(p_locale text, p_questions_id uuid, p_explanation text, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01 (5.4e rule 1). The writer of a question (in any language it was written or translated in)
-- adds or changes its source and its one-line explanation in p_locale. Once the question is approved in
-- that language, what is already there stays (a gap can still be filled), so a checked note cannot be
-- swapped after the fact.
DECLARE
  v_user uuid := auth.uid();
  v_q questions_table;
  v_expl text := btrim(COALESCE(p_explanation, ''));
  v_src text := btrim(COALESCE(p_source, ''));
  v_old_expl text; v_old_src text; v_approved boolean;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Note.sign_in');
  END IF;
  IF COALESCE(p_locale, '') = '' THEN
    RETURN jsonb_build_object('status', 'Note.no_language');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Note.not_found');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text) THEN
    RETURN jsonb_build_object('status', 'Note.not_yours');
  END IF;
  BEGIN
    PERFORM public.assert_can_contribute(v_user, 'public');
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'Note.not_allowed');
  END;
  IF length(v_expl) < 10 OR length(v_expl) > 240 THEN
    RETURN jsonb_build_object('status', 'Note.explanation_length', 'min', 10, 'max', 240);
  END IF;
  IF length(v_src) < 4 OR length(v_src) > 300 THEN
    RETURN jsonb_build_object('status', 'Note.source_length', 'min', 4, 'max', 300);
  END IF;

  v_old_expl := NULLIF(btrim(COALESCE(v_q.questions_explanation->>p_locale, '')), '');
  v_old_src := NULLIF(btrim(COALESCE(v_q.questions_source, '')), '');
  v_approved := (v_q.approval_status->>p_locale) = 'Approval.approved';
  IF v_approved THEN
    IF v_old_expl IS NOT NULL THEN v_expl := v_old_expl; END IF;
    IF v_old_src IS NOT NULL THEN v_src := v_old_src; END IF;
    IF v_old_expl IS NOT NULL AND v_old_src IS NOT NULL THEN
      RETURN jsonb_build_object('status', 'Note.locked', 'explanation', v_old_expl, 'source', v_old_src);
    END IF;
  END IF;

  UPDATE questions_table
  SET questions_explanation = questions_explanation || jsonb_build_object(p_locale, v_expl),
      questions_source = v_src,
      questions_updated_at = NOW()
  WHERE questions_id = p_questions_id;
  RETURN jsonb_build_object('status', 'Note.saved', 'explanation', v_expl, 'source', v_src, 'locked', v_approved);
END;
$function$;

CREATE OR REPLACE FUNCTION public.question_get_note(p_locale text, p_questions_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01: the note as its writer sees it on their question (this language exactly), and whether it
-- can still change (see question_set_note).
DECLARE v_user uuid := auth.uid(); v_q questions_table; v_expl text; v_src text; v_approved boolean;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Note.sign_in');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Note.not_found');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text) THEN
    RETURN jsonb_build_object('status', 'Note.not_yours');
  END IF;
  v_expl := NULLIF(btrim(COALESCE(v_q.questions_explanation->>p_locale, '')), '');
  v_src := NULLIF(btrim(COALESCE(v_q.questions_source, '')), '');
  v_approved := (v_q.approval_status->>p_locale) = 'Approval.approved';
  RETURN jsonb_build_object('status', 'Note.ok', 'explanation', v_expl, 'source', v_src, 'approved', v_approved,
                            'questions_text', (SELECT translation FROM translate(v_q.questions_identity, p_locale)),
                            'topics_id', v_q.topics_id,
                            'editable', NOT (v_approved AND v_expl IS NOT NULL AND v_src IS NOT NULL));
END;
$function$;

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
$function$;

REVOKE ALL ON FUNCTION public._question_explanation(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.question_set_note(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.question_set_note(text, uuid, text, text) TO authenticated;
REVOKE ALL ON FUNCTION public.question_get_note(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.question_get_note(text, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.quiz_review(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.quiz_review(text, uuid) TO authenticated;

DO $test$
DECLARE v_q uuid; v_writer uuid; v_other uuid; v_reviewer uuid; r jsonb; v_pool uuid; v_member uuid; v_n int; v_qn int;
BEGIN
  -- An approved English question, its writer, someone else.
  SELECT qt.questions_id, (qt.questions_created_by->>'en')::uuid INTO v_q, v_writer FROM questions_table qt
  WHERE qt.approval_status->>'en' = 'Approval.approved' AND qt.questions_created_by ? 'en' LIMIT 1;
  SELECT users_id INTO v_other FROM users_table WHERE users_id <> v_writer LIMIT 1;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  r := question_set_note('en', v_q, 'Because the record book says so.', 'https://example.org/a');
  IF r->>'status' <> 'Note.not_yours' THEN RAISE EXCEPTION 'TEST: a stranger got %', r; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_writer, 'role', 'authenticated')::text, true);
  r := question_set_note('en', v_q, 'short', 'https://example.org/a');
  IF r->>'status' <> 'Note.explanation_length' THEN RAISE EXCEPTION 'TEST: short got %', r; END IF;
  r := question_set_note('en', v_q, 'Because the record book says so.', 'https://example.org/a');
  IF r->>'status' <> 'Note.saved' THEN RAISE EXCEPTION 'TEST: save got %', r; END IF;
  -- approved and now complete: it cannot be swapped
  r := question_set_note('en', v_q, 'Something else entirely, changed later.', 'https://example.org/b');
  IF r->>'status' <> 'Note.locked' OR r->>'source' <> 'https://example.org/a' THEN RAISE EXCEPTION 'TEST: lock got %', r; END IF;
  r := question_get_note('en', v_q);
  IF r->>'explanation' <> 'Because the record book says so.' OR (r->>'editable')::boolean OR r->>'questions_text' IS NULL THEN RAISE EXCEPTION 'TEST: get got %', r; END IF;
  IF _question_explanation(v_q, 'fr') <> 'Because the record book says so.' THEN RAISE EXCEPTION 'TEST: no English fallback'; END IF;

  -- Approval gate: a reviewer cannot approve a question with no note.
  SELECT (e.value)::uuid INTO v_reviewer FROM questions_table qt, jsonb_each_text(qt.questions_reviewed_by) e
  WHERE e.key = 'en' AND e.value ~ '^[0-9a-f-]{36}$' LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_reviewer, 'role', 'authenticated')::text, true);
  SELECT qt.questions_id INTO v_q FROM questions_table qt
  JOIN users_table u ON u.users_id = v_reviewer JOIN language_table lt ON lt.language_id = u.language_id
  WHERE qt.questions_identity ? lower(lt.language_code) AND qt.questions_explanation = '{}'::jsonb LIMIT 1;
  r := evaluate_question(v_q, 'Approval.approved');
  IF r->>'reason' IS DISTINCT FROM 'needs_note' THEN RAISE EXCEPTION 'TEST: gate got %', r; END IF;
  r := evaluate_question(v_q, 'Approval.rejected');
  IF r->>'code' <> 'approval_updated' THEN RAISE EXCEPTION 'TEST: reject got %', r; END IF;

  -- The review after a game: a member of a completed pool.
  SELECT p.pools_id, m.users_id INTO v_pool, v_member FROM pools_table p
  JOIN pools_members_table m ON m.pools_id = p.pools_id
  WHERE p.pools_completed_at IS NOT NULL AND EXISTS (SELECT 1 FROM pools_question_table q WHERE q.pools_id = p.pools_id)
  ORDER BY p.pools_completed_at DESC LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_member, 'role', 'authenticated')::text, true);
  r := quiz_review('en', v_pool);
  SELECT count(*) INTO v_qn FROM pools_question_table WHERE pools_id = v_pool;
  v_n := jsonb_array_length(r->'questions');
  IF r->>'status' <> 'Review.ready' OR v_n <> v_qn THEN RAISE EXCEPTION 'TEST: review % of %: %', v_n, v_qn, left(r::text, 300); END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'questions') q, jsonb_array_elements(q->'options') o WHERE (o->>'correct')::boolean) THEN
    RAISE EXCEPTION 'TEST: no right answer shown';
  END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  IF NOT EXISTS (SELECT 1 FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_other)
     AND quiz_review('en', v_pool)->>'status' <> 'Review.not_allowed' THEN RAISE EXCEPTION 'TEST: a non-member saw the review'; END IF;

  IF position('explanation' IN pg_get_functiondef('public.practice_answer(text,uuid,integer,jsonb,jsonb)'::regprocedure)) = 0 THEN RAISE EXCEPTION 'TEST: practice_answer'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK note=saved,locked gate=needs_note review=% questions', v_n;
END
$test$;
ROLLBACK;
