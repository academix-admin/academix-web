BEGIN;
CREATE OR REPLACE FUNCTION public.get_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text)
 RETURNS SETOF questions_table
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN QUERY
    SELECT qt.*
    FROM questions_table qt
 
    -- Materialize all translate()/decontrol() calls once per row
    -- using LATERAL. Each fires exactly once regardless of how many
    -- conditions reference the result.
    CROSS JOIN LATERAL (
        SELECT translation AS identity_translation
        FROM translate(qt.questions_identity, p_locale)
    ) tr_identity
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id
        FROM translate(qt.questions_created_by, p_locale)
    ) tr_creator
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS reviewer_id
        FROM translate(qt.questions_reviewed_by, p_locale)
    ) tr_reviewer
    CROSS JOIN LATERAL (
        SELECT translation AS status_translation
        FROM translate(qt.approval_status, p_locale)
    ) tr_status
    CROSS JOIN LATERAL (
        SELECT value AS lang_ok
        FROM decontrol(qt.language_control, p_locale, p_locale)
    ) dc_lang
    CROSS JOIN LATERAL (
        SELECT value AS country_ok
        FROM decontrol(qt.country_control, p_country, p_locale)
    ) dc_country
    CROSS JOIN LATERAL (
        SELECT value AS gender_ok
        FROM decontrol(qt.gender_control, p_gender, p_locale)
    ) dc_gender
    CROSS JOIN LATERAL (
        SELECT value AS age_ok
        FROM decontrol(qt.age_control, p_age, p_locale)
    ) dc_age
 
    WHERE
        -- Index-friendly filter first — eliminates most rows before
        -- the lateral joins even execute for those rows.
        qt.topics_id       = p_topic_id
        AND qt.questions_visible = p_visible
        -- _quiz_04p: a practice question never goes into a paid game.
        AND qt.questions_bank = 'paid'
 
        -- Now filter on the pre-materialized values
        AND tr_identity.identity_translation IS NOT NULL
        AND tr_creator.creator_id  <> p_user_id
        AND tr_reviewer.reviewer_id <> p_user_id
        AND dc_lang.lang_ok       = true
        AND dc_country.country_ok = true
        AND dc_gender.gender_ok   = true
        AND dc_age.age_ok         = true
        AND tr_status.status_translation = p_status
 
        -- Tracker exclusion: user has not already completed this question
        AND NOT EXISTS (
            SELECT 1
            FROM question_tracker_table qtt
            JOIN pools_question_table pqt
                ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.questions_id                          = qt.questions_id
              AND qtt.users_id                              = p_user_id
              AND qtt.question_tracker_question_status      = p_tracker_status
        );
END;
$function$;

CREATE OR REPLACE FUNCTION public._practice_eligible(p_user uuid, p_topic uuid, p_locale text)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT qt.questions_id
  FROM questions_table qt
  WHERE qt.topics_id = p_topic
    AND qt.questions_visible
    AND EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id)
    AND (SELECT translation FROM translate(qt.questions_identity, p_locale)) IS NOT NULL
    AND (SELECT translation FROM translate(qt.approval_status, p_locale)) = 'Approval.approved'
    AND COALESCE((SELECT value FROM decontrol(qt.language_control, p_locale, p_locale) LIMIT 1), false)
    AND (
      qt.questions_bank = 'practice'
      OR (p_user IS NOT NULL AND (
            (SELECT translation FROM translate(qt.questions_created_by, p_locale)) = p_user::text
         OR (SELECT translation FROM translate(qt.questions_reviewed_by, p_locale)) = p_user::text
         OR EXISTS (
              SELECT 1
              FROM question_tracker_table t
              JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
              JOIN pools_table pt ON pt.pools_id = pqt.pools_id
              WHERE pqt.questions_id = qt.questions_id
                AND t.users_id = p_user
                AND t.question_tracker_question_status = 'Question.completed'
                AND pt.pools_completed_at IS NOT NULL)))
    )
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

DROP FUNCTION IF EXISTS public.answer_report_decide(text, uuid, text, text);
DROP FUNCTION IF EXISTS public.answer_report_preview(text, uuid);
DROP FUNCTION IF EXISTS public.answer_reports(text);
DROP FUNCTION IF EXISTS public.report_answer(text, uuid, uuid, text, text);
DROP FUNCTION IF EXISTS public._correction_pools(uuid);
DROP FUNCTION IF EXISTS public._correction_ranks(uuid, uuid);
-- Reports, corrections, payments and the question columns stay: they record money paid and decisions made.
COMMIT;
