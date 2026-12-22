-- _quiz_06 TEST (dry run).
BEGIN;
CREATE OR REPLACE FUNCTION public.submit_question_tracker(p_locale text, p_submission jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid;
    result                  JSONB := '{"status": null, "question_status": null, "pools_details": null, "options_selected": null, "error": null}';
    active_pool             RECORD;
    pool_question_id        UUID;
    question_id             UUID;
    time_taken              NUMERIC;
    option_data             JSONB[];
    new_tracker_id          UUID;
    pool_details            RECORD;
    question_status         TEXT;
    submit_option_length    INT;
    original_options        UUID[];
    original_identity       JSONB[];
    original_option_length  INT;
    question_type           TEXT;
    submitted_slider_value  NUMERIC;
    correct_slider_value    NUMERIC;
    is_option_data_empty    BOOLEAN := TRUE;
    option_element          JSONB;
    match_count             INT;
    i                       INT;
    options_selected        TEXT[];   -- ← ADDED
    v_time_limit            NUMERIC;  -- _quiz_01
    v_serve                 RECORD;   -- _quiz_03
    v_late                  BOOLEAN := FALSE;  -- _quiz_03
BEGIN

  -- [gate] server-authoritative identity via public.gate_check
  SELECT users_id INTO p_user_id FROM public.gate_check(NULL, p_locale);
    -- ── [1] Validate required parameters ─────────────────────────────────────
    IF p_user_id IS NULL OR p_submission IS NULL THEN
        result := jsonb_set(result, '{status}', '"Submission.error"');
        RETURN result;
    END IF;

    -- ── [2] Extract values from submission JSON ───────────────────────────────
    pool_question_id := (p_submission->>'pools_question_id')::UUID;
    time_taken       := (p_submission->>'time_taken')::NUMERIC;

    option_data := CASE
        WHEN p_submission->'option_data' IS NULL THEN ARRAY[]::JSONB[]
        WHEN jsonb_typeof(p_submission->'option_data') = 'array'
        THEN ARRAY(SELECT jsonb_array_elements(p_submission->'option_data'))
        ELSE ARRAY[]::JSONB[]
    END;

    IF pool_question_id IS NULL OR time_taken IS NULL THEN
        result := jsonb_set(result, '{status}', '"Submission.error"');
        RETURN result;
    END IF;

    -- ── [3] Validate option_data is not empty ─────────────────────────────────
    -- At least one element must have a non-null options_id and options_identity
    IF option_data IS NOT NULL AND array_length(option_data, 1) > 0 THEN
        FOREACH option_element IN ARRAY option_data LOOP
            IF option_element->>'options_id'       IS NOT NULL AND
               option_element->>'options_id'       != ''       AND
               option_element->>'options_identity' IS NOT NULL
            THEN
                is_option_data_empty := FALSE;
                EXIT;
            END IF;
        END LOOP;
    END IF;

    IF is_option_data_empty THEN
        result := jsonb_set(result, '{status}', '"Submission.error"');
        RETURN result;
    END IF;

    -- ── [4] Verify pool exists and is accepting submissions ───────────────────
    SELECT pt.* INTO active_pool
    FROM pools_question_table pqt
    JOIN pools_table pt ON pqt.pools_id = pt.pools_id
    WHERE pqt.pools_question_id = pool_question_id;

    -- _quiz_01: answers count only while play is open: from the start (the start_pool countdown
    -- has run out) until the play period ends. The old check named a job that does not exist
    -- ('PoolJob.pool_closed'), so answers before the start and after the end were accepted.
    -- And only a member of the pool answers its questions.
    IF NOT FOUND
       OR active_pool.pools_allow_submission = FALSE
       OR active_pool.pools_status <> 'Pools.active'
       OR NOT (
           (active_pool.pools_job = 'PoolJob.start_pool'
            AND NOW() >= (active_pool.pools_job_end_at)::TIMESTAMPTZ)
           OR (active_pool.pools_job = 'PoolJob.pool_period'
            AND NOW() < (active_pool.pools_job_end_at)::TIMESTAMPTZ)
       )
       OR NOT EXISTS (
           SELECT 1 FROM pools_members_table pmt
           WHERE pmt.pools_id = active_pool.pools_id AND pmt.users_id = p_user_id
       )
    THEN
        result := jsonb_set(result, '{status}', '"Submission.no_active"');
        RETURN result;
    END IF;

    -- Resolve question_id from the pool question
    SELECT pqt.questions_id INTO question_id
    FROM pools_question_table pqt
    WHERE pqt.pools_question_id = pool_question_id;

    -- _quiz_01: the phone's time is kept for display only and held to the question's limit.
    -- Ties are decided by the server's clock (grade_pool_quiz), not by this number.
    SELECT qtit.question_time_value INTO v_time_limit
    FROM questions_table qt
    JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
    WHERE qt.questions_id = question_id;
    time_taken := GREATEST(time_taken, 0);
    IF v_time_limit IS NOT NULL AND v_time_limit > 0 THEN
        time_taken := LEAST(time_taken, v_time_limit);
    END IF;

    -- _quiz_03: a question served one at a time (quiz_next_question / quiz_reveal_options) is timed
    -- by the server, from when its options were shown to now; the phone's number is not used. An
    -- answer more than 3 s past the limit counts as a miss. A question never served this way (the
    -- previous app, for one release) keeps the held phone time above.
    SELECT s.served_at, s.revealed_at INTO v_serve
    FROM pools_question_serve_table s
    WHERE s.pools_question_id = pool_question_id AND s.users_id = p_user_id;
    IF FOUND THEN
        IF v_serve.revealed_at IS NULL THEN
            result := jsonb_set(result, '{status}', '"Submission.error"');
            RETURN result;
        END IF;
        time_taken := GREATEST(0, EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.revealed_at)))::NUMERIC;
        IF v_time_limit IS NOT NULL AND v_time_limit > 0 THEN
            v_late := time_taken > v_time_limit + 3;
            time_taken := LEAST(time_taken, v_time_limit);
        END IF;
    END IF;

    -- ── [5] Insert tracker row ────────────────────────────────────────────────
    -- ON CONFLICT DO NOTHING is the atomic duplicate guard.
    -- If the unique constraint (pools_question_id, users_id) fires,
    -- RETURNING yields nothing and new_tracker_id stays NULL → duplicate path.
    -- No pre-check SELECT needed — that pattern has a race condition window.
    INSERT INTO question_tracker_table (
        users_id,
        pools_question_id,
        question_tracker_time_taken
    ) VALUES (
        p_user_id,
        pool_question_id,
        time_taken
    )
    ON CONFLICT (pools_question_id, users_id) DO NOTHING
    RETURNING question_tracker_id INTO new_tracker_id;

    IF new_tracker_id IS NULL THEN
        result := jsonb_set(result, '{status}', '"Submission.duplicate"');
        RETURN result;
    END IF;

    -- ── [6] Insert submitted options ──────────────────────────────────────────
    submit_option_length := array_length(option_data, 1)::INT;

    FOR i IN 1..submit_option_length LOOP
        INSERT INTO option_tracker_table (
            question_tracker_id,
            options_id,
            option_tracker_identity
        ) VALUES (
            new_tracker_id,
            (option_data[i]->>'options_id')::UUID,
            (option_data[i]->>'options_identity')::TEXT
        );
    END LOOP;

    -- ── [6b] Resolve display labels for submitted options ─────────────────────
    -- Joins back through option_tracker_table using new_tracker_id so only
    -- this user's just-inserted selections are included. translate() resolves
    -- each options_identity JSONB to the locale-appropriate display string.
    SELECT array_agg(
        (SELECT translation FROM translate(ot.options_identity, p_locale))
        ORDER BY ot.options_id
    )
    INTO options_selected
    FROM option_tracker_table ott
    JOIN options_table ot ON ot.options_id = ott.options_id
    WHERE ott.question_tracker_id = new_tracker_id;

    -- ── [7] Load correct answers ──────────────────────────────────────────────
    -- ORDER BY options_id ensures a deterministic array for positional grading.
    SELECT
        array_agg(ot.options_id       ORDER BY ot.options_id),
        array_agg(ot.options_identity ORDER BY ot.options_id),
        qtt.question_type_local_identity
    INTO original_options, original_identity, question_type
    FROM options_table ot
    JOIN questions_table qt  ON qt.questions_id  = ot.questions_id
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE ot.questions_id = question_id
      AND ot.options_is_correct = TRUE
    GROUP BY qtt.question_type_local_identity;

    original_option_length := array_length(original_options, 1)::INT;

    -- ── [8] Grade submission by question type ─────────────────────────────────
    CASE question_type

        -- Single correct answer; a reverse question (_quiz_06) marks the wrong statement to pick
        WHEN 'QuestionType.one_choice', 'QuestionType.reverse' THEN
            IF submit_option_length = 1 AND
               (option_data[1]->>'options_id')::UUID = original_options[1]
            THEN
                question_status := 'Question.completed';
            ELSE
                question_status := 'Question.failed';
            END IF;

        -- Boolean correct answer
        WHEN 'QuestionType.true_false' THEN
            IF submit_option_length = 1 AND
               (option_data[1]->>'options_id')::UUID = original_options[1]
            THEN
                question_status := 'Question.completed';
            ELSE
                question_status := 'Question.failed';
            END IF;

        -- Numeric range answer — compare at 3dp to absorb float noise
        WHEN 'QuestionType.slider' THEN
            submitted_slider_value := ROUND((option_data[1]->>'options_identity')::NUMERIC, 3);
            correct_slider_value   := ROUND(
                (SELECT translation FROM translate(original_identity[1], p_locale))::NUMERIC, 3
            );

            IF submit_option_length = 1 AND
               (option_data[1]->>'options_id')::UUID = original_options[1] AND
               submitted_slider_value = correct_slider_value
            THEN
                question_status := 'Question.completed';
            ELSE
                question_status := 'Question.failed';
            END IF;

        -- Text fill — case-insensitive, trimmed comparison
        WHEN 'QuestionType.fill_gap' THEN
            IF submit_option_length = 1 AND
               (option_data[1]->>'options_id')::UUID = original_options[1] AND
               LOWER(TRIM(option_data[1]->>'options_identity')) =
               LOWER(TRIM((SELECT translation FROM translate(original_identity[1], p_locale))::TEXT))
            THEN
                question_status := 'Question.completed';
            ELSE
                question_status := 'Question.failed';
            END IF;

        -- Multiple correct answers — order-independent set comparison.
        -- Counts how many submitted option_ids appear in the correct set.
        -- All must match and counts must be equal — no extras, no missing.
        WHEN 'QuestionType.multiple_choice' THEN
            IF submit_option_length = original_option_length THEN

                SELECT COUNT(*) INTO match_count
                FROM unnest(original_options) correct_id
                WHERE correct_id = ANY(
                    ARRAY(
                        SELECT (option_data[j]->>'options_id')::UUID
                        FROM generate_series(1, submit_option_length) j
                    )
                );

                IF match_count = original_option_length THEN
                    question_status := 'Question.completed';
                ELSE
                    question_status := 'Question.failed';
                END IF;

            ELSE
                question_status := 'Question.failed';
            END IF;

        ELSE
            question_status := 'Question.failed';

    END CASE;

    -- ── [9] Persist final grade ───────────────────────────────────────────────
    IF v_late THEN
        question_status := 'Question.failed';  -- _quiz_03: past the time limit
    END IF;

    UPDATE question_tracker_table
    SET question_tracker_question_status = question_status,
        -- _quiz_03: what the quiz screen noticed while this question was open (left the app or tab,
        -- focus lost, copy or paste, answered faster than reading allows). Kept for the integrity
        -- score and for review (_quiz_04); never acted on alone.
        question_tracker_signals = CASE WHEN jsonb_typeof(p_submission->'signals') = 'object' THEN p_submission->'signals' END
    WHERE question_tracker_id = new_tracker_id;

    -- ── [10] Build and return result ──────────────────────────────────────────
    SELECT pt.* INTO pool_details
    FROM pools_table pt
    WHERE pt.pools_id = active_pool.pools_id;

    result := jsonb_set(result, '{status}',           '"Submission.success"');
    result := jsonb_set(result, '{question_status}',  to_jsonb(question_status));
    result := jsonb_set(result, '{pools_details}',    to_jsonb(pool_details));
    result := jsonb_set(result, '{options_selected}', to_jsonb(options_selected));  -- ← ADDED

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}',  to_jsonb(SQLERRM));
        result := jsonb_set(result, '{status}', '"Submission.error"');
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public._practice_grade(p_question uuid, p_locale text, p_options jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_type text; v_ids uuid[]; v_idents jsonb[]; n int; m int;
BEGIN
  SELECT array_agg(ot.options_id ORDER BY ot.options_id), array_agg(ot.options_identity ORDER BY ot.options_id), qtt.question_type_local_identity
  INTO v_ids, v_idents, v_type
  FROM options_table ot
  JOIN questions_table qt ON qt.questions_id = ot.questions_id
  JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  WHERE ot.questions_id = p_question AND ot.options_is_correct
  GROUP BY qtt.question_type_local_identity;
  n := CASE WHEN jsonb_typeof(p_options) = 'array' THEN jsonb_array_length(p_options) ELSE 0 END;
  IF v_ids IS NULL OR n = 0 THEN
    RETURN false;
  END IF;
  CASE v_type
    WHEN 'QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.reverse' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1];
    WHEN 'QuestionType.slider' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND ROUND((p_options->0->>'options_identity')::numeric, 3) = ROUND((SELECT translation FROM translate(v_idents[1], p_locale))::numeric, 3);
    WHEN 'QuestionType.fill_gap' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND LOWER(TRIM(p_options->0->>'options_identity')) = LOWER(TRIM((SELECT translation FROM translate(v_idents[1], p_locale))));
    WHEN 'QuestionType.multiple_choice' THEN
      IF n <> cardinality(v_ids) THEN
        RETURN false;
      END IF;
      SELECT count(*) INTO m FROM unnest(v_ids) c
      WHERE c IN (SELECT (e->>'options_id')::uuid FROM jsonb_array_elements(p_options) e);
      RETURN m = cardinality(v_ids);
    ELSE
      RETURN false;
  END CASE;
EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range OR data_exception THEN
  RETURN false;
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

CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('status', 'Practice.topics', 'topics', COALESCE(jsonb_agg(x.j ORDER BY x.n DESC), '[]'::jsonb))
  FROM (
    SELECT _practice_topic_json(t.topics_id, p_locale) || jsonb_build_object('questions', count(*)) AS j, count(*) AS n
    FROM topics_table t
    CROSS JOIN LATERAL _practice_eligible(NULL, t.topics_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE t.topics_visible
      AND qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY t.topics_id
    HAVING count(*) >= 3
    ORDER BY count(*) DESC
    LIMIT 30
  ) x
$function$;

INSERT INTO public.question_type_table (question_type_local_identity, question_type_identity, question_type_available)
SELECT 'QuestionType.reverse', '{"en": "PICK THE WRONG ONE", "fr": "TROUVER LA FAUSSE", "default": "PICK THE WRONG ONE"}'::jsonb, true
WHERE NOT EXISTS (SELECT 1 FROM public.question_type_table WHERE question_type_local_identity = 'QuestionType.reverse');

DO $test$
DECLARE v_type uuid; v_topic uuid; v_q uuid; v_right uuid; v_other uuid; v_listed int;
BEGIN
  SELECT question_type_id INTO STRICT v_type FROM question_type_table WHERE question_type_local_identity = 'QuestionType.reverse' AND question_type_available;
  SELECT (fetch_question_types('en')->>'question_type_id')::uuid INTO v_right FROM fetch_question_types('en') WHERE (fetch_question_types->>'question_type_local_identity') = 'QuestionType.reverse';
  IF v_right IS NULL THEN RAISE EXCEPTION 'TEST: the type is not offered to the forms'; END IF;

  -- A reverse question borrowed from a one-choice one: switch its type; its marked option is the one to pick.
  SELECT qt.questions_id, qt.topics_id INTO v_q, v_topic FROM questions_table qt
  JOIN question_type_table qtt USING (question_type_id) WHERE qtt.question_type_local_identity = 'QuestionType.one_choice' LIMIT 1;
  UPDATE questions_table SET question_type_id = v_type WHERE questions_id = v_q;
  SELECT options_id INTO v_right FROM options_table WHERE questions_id = v_q AND options_is_correct LIMIT 1;
  SELECT options_id INTO v_other FROM options_table WHERE questions_id = v_q AND NOT options_is_correct LIMIT 1;
  IF NOT _practice_grade(v_q, 'en', jsonb_build_array(jsonb_build_object('options_id', v_right))) THEN RAISE EXCEPTION 'TEST: the wrong statement, picked, was not right'; END IF;
  IF _practice_grade(v_q, 'en', jsonb_build_array(jsonb_build_object('options_id', v_other))) THEN RAISE EXCEPTION 'TEST: a true statement, picked, was right'; END IF;
  IF _practice_grade(v_q, 'en', jsonb_build_array(jsonb_build_object('options_id', v_right), jsonb_build_object('options_id', v_other))) THEN RAISE EXCEPTION 'TEST: two picks were right'; END IF;
  IF position('QuestionType.reverse' IN pg_get_functiondef('public.submit_question_tracker'::regproc)) = 0 THEN RAISE EXCEPTION 'TEST: live grading misses the type'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK reverse_type=% graded=ok', left(v_type::text, 8);
END
$test$;
ROLLBACK;
