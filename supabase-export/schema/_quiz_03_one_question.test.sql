-- _quiz_03 TEST (dry run): builds everything in a transaction, makes a throwaway active pool with one
-- real member and three questions, plays it through the new functions as that member, and raises
-- DRYRUN_OK. Nothing is kept (the scheduler request queued by the pool insert is dropped too).
BEGIN;
-- 1. Live seat count: the pool's row carries how many have joined, kept by a trigger, so Realtime
--    tells every waiting screen the moment someone joins or leaves (the 10 s count loops are gone).
ALTER TABLE public.pools_table ADD COLUMN IF NOT EXISTS pools_members_count integer NOT NULL DEFAULT 0;
UPDATE public.pools_table p
SET pools_members_count = (SELECT count(*) FROM public.pools_members_table m WHERE m.pools_id = p.pools_id)
WHERE p.pools_status IN ('Pools.open', 'Pools.sealed', 'Pools.active');

CREATE OR REPLACE FUNCTION public.quiz_count_pool_members()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03: keeps pools_table.pools_members_count true on every join and leave.
DECLARE
    v_pool UUID := COALESCE(NEW.pools_id, OLD.pools_id);
BEGIN
    UPDATE pools_table
    SET pools_members_count = (SELECT count(*) FROM pools_members_table WHERE pools_id = v_pool)
    WHERE pools_id = v_pool;
    RETURN NULL;
END;
$function$;
DROP TRIGGER IF EXISTS quiz_count_pool_members ON public.pools_members_table;
CREATE TRIGGER quiz_count_pool_members
AFTER INSERT OR DELETE ON public.pools_members_table
FOR EACH ROW EXECUTE FUNCTION public.quiz_count_pool_members();
REVOKE EXECUTE ON FUNCTION public.quiz_count_pool_members() FROM PUBLIC, anon, authenticated;

-- 2. When each player was served each question, and when its options were shown.
CREATE TABLE IF NOT EXISTS public.pools_question_serve_table (
    pools_question_id uuid NOT NULL REFERENCES public.pools_question_table(pools_question_id) ON DELETE CASCADE,
    users_id          uuid NOT NULL,
    served_at         timestamptz NOT NULL DEFAULT clock_timestamp(),
    reveal_after_ms   integer NOT NULL,
    revealed_at       timestamptz,
    PRIMARY KEY (pools_question_id, users_id)
);
ALTER TABLE public.pools_question_serve_table ENABLE ROW LEVEL SECURITY;  -- no policies: only the quiz functions use it
REVOKE ALL ON public.pools_question_serve_table FROM PUBLIC, anon, authenticated;

-- 3. What the quiz screen noticed while a question was open.
ALTER TABLE public.question_tracker_table ADD COLUMN IF NOT EXISTS question_tracker_signals jsonb;

CREATE OR REPLACE FUNCTION public.quiz_next_question(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03 (APM: question first, per-player order, server timing). The next question for the
-- caller, without its options: a question served and not yet answered comes back (the app was
-- reopened), otherwise the next one in this player's own order (same questions for everyone in the
-- pool, so the match stays fair). Records when it was served; the options come from
-- quiz_reveal_options after `reveal_in_ms`. Members only, only while play is open.
DECLARE
    v_user UUID; v_country TEXT; v_gender TEXT; v_age TEXT;
    v_pool RECORD;
    v_next RECORD;
    v_total INT;
    v_done INT;
    v_delay INT;
    v_serve RECORD;
BEGIN
    SELECT g.users_id, g.country, g.gender, g.age INTO v_user, v_country, v_gender, v_age FROM public.gate_check(NULL, p_locale) g;
    IF v_user IS NULL THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id;
    IF NOT FOUND
      OR v_pool.pools_status <> 'Pools.active'
      OR v_pool.pools_allow_submission IS NOT TRUE
      OR NOT (
          (v_pool.pools_job = 'PoolJob.start_pool' AND NOW() >= v_pool.pools_job_end_at::timestamptz)
          OR (v_pool.pools_job = 'PoolJob.pool_period' AND NOW() < v_pool.pools_job_end_at::timestamptz)
      )
      OR NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = v_pool.pools_id AND m.users_id = v_user)
    THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT count(*) INTO v_total FROM pools_question_table WHERE pools_id = p_pool_id;
    SELECT count(*) INTO v_done
    FROM question_tracker_table qtt
    JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
    WHERE pqt.pools_id = p_pool_id AND qtt.users_id = v_user;

    SELECT pqt.pools_question_id, pqt.questions_id INTO v_next
    FROM pools_question_table pqt
    LEFT JOIN pools_question_serve_table s ON s.pools_question_id = pqt.pools_question_id AND s.users_id = v_user
    WHERE pqt.pools_id = p_pool_id
      AND NOT EXISTS (SELECT 1 FROM question_tracker_table t
                      WHERE t.pools_question_id = pqt.pools_question_id AND t.users_id = v_user)
    ORDER BY (s.served_at IS NULL), md5(p_pool_id::text || v_user::text || pqt.pools_question_id::text)
    LIMIT 1;

    IF v_next.pools_question_id IS NULL THEN
        RETURN jsonb_build_object('status', 'Quiz.done', 'answered', v_done, 'total', v_total);
    END IF;

    -- Reading time before the options: about 35 ms a character, between 1.2 s and 3 s.
    SELECT GREATEST(1200, LEAST(3000, length(COALESCE((SELECT translation FROM translate(qt.questions_identity, p_locale)), '')) * 35))
    INTO v_delay
    FROM questions_table qt WHERE qt.questions_id = v_next.questions_id;

    INSERT INTO pools_question_serve_table (pools_question_id, users_id, reveal_after_ms)
    VALUES (v_next.pools_question_id, v_user, COALESCE(v_delay, 1500))
    ON CONFLICT (pools_question_id, users_id) DO NOTHING;

    SELECT served_at, reveal_after_ms, revealed_at INTO v_serve
    FROM pools_question_serve_table
    WHERE pools_question_id = v_next.pools_question_id AND users_id = v_user;

    RETURN (
        SELECT jsonb_build_object(
            'status', 'Question.served',
            'answered', v_done,
            'total', v_total,
            'position', v_done + 1,
            'reveal_in_ms', GREATEST(0, v_serve.reveal_after_ms - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.served_at)) * 1000)::INT),
            'revealed', v_serve.revealed_at IS NOT NULL,
            'question', jsonb_build_object(
                'pools_question_id', v_next.pools_question_id,
                'question_data', jsonb_build_object(
                    'questions_id', qt.questions_id,
                    'questions_image', qt.questions_image,
                    'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale))
                ),
                'options_data', NULL,
                'question_time_data', jsonb_build_object(
                    'question_time_id', qtit.question_time_id,
                    'question_time_value', qtit.question_time_value
                ),
                'question_type_data', jsonb_build_object(
                    'question_type_id', qtt.question_type_id,
                    'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale)),
                    'question_type_local_identity', qtt.question_type_local_identity
                )
            )
        )
        FROM questions_table qt
        LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
        LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
        WHERE qt.questions_id = v_next.questions_id
    );
END;
$function$;
CREATE OR REPLACE FUNCTION public.quiz_reveal_options(p_locale text, p_pools_question_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03 (APM: question first). The options of a question already served to the caller, once its
-- reading time has passed, in this player's own order; records when they were shown (the start of
-- the answer clock). Too early: the wait left, no options.
DECLARE
    v_user UUID; v_country TEXT; v_gender TEXT; v_age TEXT;
    v_pool RECORD;
    v_serve RECORD;
    v_question UUID;
    v_type TEXT;
    v_limit NUMERIC;
    v_wait INT;
    v_options JSONB;
BEGIN
    SELECT g.users_id, g.country, g.gender, g.age INTO v_user, v_country, v_gender, v_age FROM public.gate_check(NULL, p_locale) g;
    IF v_user IS NULL THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT pt.* INTO v_pool
    FROM pools_question_table pqt JOIN pools_table pt ON pt.pools_id = pqt.pools_id
    WHERE pqt.pools_question_id = p_pools_question_id;
    IF NOT FOUND
      OR v_pool.pools_status <> 'Pools.active'
      OR v_pool.pools_allow_submission IS NOT TRUE
      OR NOT (
          (v_pool.pools_job = 'PoolJob.start_pool' AND NOW() >= v_pool.pools_job_end_at::timestamptz)
          OR (v_pool.pools_job = 'PoolJob.pool_period' AND NOW() < v_pool.pools_job_end_at::timestamptz)
      )
      OR NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = v_pool.pools_id AND m.users_id = v_user)
    THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT * INTO v_serve FROM pools_question_serve_table
    WHERE pools_question_id = p_pools_question_id AND users_id = v_user;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('status', 'Options.not_served');
    END IF;

    v_wait := v_serve.reveal_after_ms - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.served_at)) * 1000)::INT;
    IF v_serve.revealed_at IS NULL AND v_wait > 0 THEN
        RETURN jsonb_build_object('status', 'Options.too_soon', 'wait_ms', v_wait);
    END IF;

    UPDATE pools_question_serve_table
    SET revealed_at = COALESCE(revealed_at, clock_timestamp())
    WHERE pools_question_id = p_pools_question_id AND users_id = v_user
    RETURNING revealed_at INTO v_serve.revealed_at;

    SELECT pqt.questions_id, qtt.question_type_local_identity, qtit.question_time_value
    INTO v_question, v_type, v_limit
    FROM pools_question_table pqt
    JOIN questions_table qt ON qt.questions_id = pqt.questions_id
    LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
    WHERE pqt.pools_question_id = p_pools_question_id;

    SELECT jsonb_agg(o ORDER BY md5(v_user::text || (o->>'options_id')))
    INTO v_options
    FROM get_pool_question_options(v_country, p_locale, v_gender, v_age, v_user, v_question, v_type) o;

    RETURN jsonb_build_object(
        'status', 'Options.ready',
        'options_data', COALESCE(v_options, '[]'::jsonb),
        'time_left_ms', GREATEST(0, (COALESCE(v_limit, 0) * 1000)::INT - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.revealed_at)) * 1000)::INT)
    );
END;
$function$;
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

        -- Single correct answer
        WHEN 'QuestionType.one_choice' THEN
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
DO $test$
DECLARE
  v_user UUID; v_topic UUID; v_ch UUID; v_pool UUID; r JSONB; r2 JSONB; r3 JSONB; s JSONB; v_pq UUID; v_opt JSONB; v_count INT; v_time NUMERIC; v_first UUID; v_second UUID;
BEGIN
  SELECT m.users_id INTO v_user FROM pools_members_table m ORDER BY m.pools_members_created_at DESC LIMIT 1;
  SELECT ct.challenge_id INTO v_ch FROM challenge_table ct LIMIT 1;
  -- A topic with at least three questions that have options.
  SELECT qt.topics_id INTO v_topic FROM questions_table qt
  WHERE EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id)
  GROUP BY qt.topics_id HAVING count(*) >= 3 LIMIT 1;
  IF v_user IS NULL OR v_topic IS NULL THEN RAISE EXCEPTION 'TEST: no member or topic'; END IF;

  INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_visible) VALUES (v_topic, v_ch, 'en', TRUE) RETURNING pools_id INTO v_pool;
  INSERT INTO pools_members_table (pools_id, users_id) VALUES (v_pool, v_user);
  SELECT pools_members_count INTO v_count FROM pools_table WHERE pools_id = v_pool;
  IF v_count <> 1 THEN RAISE EXCEPTION 'TEST: seat count %', v_count; END IF;
  INSERT INTO pools_question_table (pools_id, questions_id, users_id)
  SELECT v_pool, qt.questions_id, v_user FROM questions_table qt
  WHERE qt.topics_id = v_topic AND EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id) LIMIT 3;
  UPDATE pools_table SET pools_status = 'Pools.active', pools_job = 'PoolJob.pool_period', pools_allow_submission = TRUE,
         pools_starting_at = NOW()::text, pools_job_end_at = (NOW() + INTERVAL '10 minutes')::text WHERE pools_id = v_pool;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);

  r := quiz_next_question('en', v_pool);
  IF r->>'status' <> 'Question.served' OR (r->'question'->'options_data') <> 'null'::jsonb THEN RAISE EXCEPTION 'TEST: next %', r; END IF;
  v_pq := (r->'question'->>'pools_question_id')::uuid;
  v_first := v_pq;
  r2 := quiz_reveal_options('en', v_pq);
  IF r2->>'status' <> 'Options.too_soon' THEN RAISE EXCEPTION 'TEST: reveal too early gave %', r2->>'status'; END IF;
  -- The same question comes back until it is answered.
  r3 := quiz_next_question('en', v_pool);
  IF (r3->'question'->>'pools_question_id')::uuid <> v_pq THEN RAISE EXCEPTION 'TEST: a served question did not come back'; END IF;

  UPDATE pools_question_serve_table SET served_at = clock_timestamp() - INTERVAL '5 seconds' WHERE pools_question_id = v_pq AND users_id = v_user;
  r2 := quiz_reveal_options('en', v_pq);
  IF r2->>'status' <> 'Options.ready' OR jsonb_array_length(r2->'options_data') = 0 THEN RAISE EXCEPTION 'TEST: reveal %', r2; END IF;
  v_opt := r2->'options_data'->0;
  UPDATE pools_question_serve_table SET revealed_at = clock_timestamp() - INTERVAL '2 seconds' WHERE pools_question_id = v_pq AND users_id = v_user;

  s := submit_question_tracker('en', jsonb_build_object('pools_question_id', v_pq, 'time_taken', 0.01,
         'option_data', jsonb_build_array(jsonb_build_object('options_id', v_opt->>'options_id', 'options_identity', COALESCE(v_opt->>'options_identity', 'x'))),
         'signals', jsonb_build_object('left_app', 1)));
  IF s->>'status' <> 'Submission.success' THEN RAISE EXCEPTION 'TEST: submit %', s; END IF;
  SELECT question_tracker_time_taken INTO v_time FROM question_tracker_table WHERE pools_question_id = v_pq AND users_id = v_user;
  IF v_time < 1.5 THEN RAISE EXCEPTION 'TEST: the phone time (0.01) was used: %', v_time; END IF;
  IF NOT EXISTS (SELECT 1 FROM question_tracker_table WHERE pools_question_id = v_pq AND users_id = v_user AND question_tracker_signals->>'left_app' = '1') THEN
    RAISE EXCEPTION 'TEST: signals not kept';
  END IF;

  r := quiz_next_question('en', v_pool);
  v_second := (r->'question'->>'pools_question_id')::uuid;
  IF r->>'position' <> '2' OR v_second = v_first THEN RAISE EXCEPTION 'TEST: second question %', r; END IF;

  DELETE FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_user;
  SELECT pools_members_count INTO v_count FROM pools_table WHERE pools_id = v_pool;
  IF v_count <> 0 THEN RAISE EXCEPTION 'TEST: seat count after leave %', v_count; END IF;

  RAISE EXCEPTION 'DRYRUN_OK served=% revealed=% time=% second=%', r3->>'position', jsonb_array_length(r2->'options_data'), v_time, r->>'position';
END
$test$;
ROLLBACK;
