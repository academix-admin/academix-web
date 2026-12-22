-- _quiz_01 ROLLBACK: the mirror's definitions, and the trigger and sweeper removed.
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

    IF NOT FOUND
       OR active_pool.pools_allow_submission = FALSE
       OR active_pool.pools_job = 'PoolJob.pool_ended'
       OR (
           active_pool.pools_job = 'PoolJob.pool_closed'
           AND NOW()::TIMESTAMPTZ >= (active_pool.pools_job_end_at)::TIMESTAMPTZ
       )
    THEN
        result := jsonb_set(result, '{status}', '"Submission.no_active"');
        RETURN result;
    END IF;

    -- Resolve question_id from the pool question
    SELECT pqt.questions_id INTO question_id
    FROM pools_question_table pqt
    WHERE pqt.pools_question_id = pool_question_id;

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
    UPDATE question_tracker_table
    SET question_tracker_question_status = question_status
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

CREATE OR REPLACE FUNCTION public.authorized_quiz_pool_questions(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid;
  p_country text;
  p_gender text;
  p_age text;
    result JSONB := '{"status": null, "pools_question": [], "pools_quiz": null, "error": null, "called": "500"}';
    questions JSONB[];
    pool RECORD;
BEGIN
  -- [gate] server-authoritative identity + demographics via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age FROM public.gate_check(NULL, p_locale);
    -- Get pool record
    SELECT * INTO pool 
    FROM pools_table pt 
    WHERE pt.pools_id = p_pool_id;

    -- Check if pool exists
    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"Pool.not_found"');
        RETURN result;
    END IF;

    -- Check pool status and job 
    IF pool.pools_status = 'Pools.active'
   AND (
       pool.pools_job = 'PoolJob.pool_period'
       OR (
           pool.pools_job = 'PoolJob.start_pool'
           AND (NOW())::TEXT >= (pool.pools_job_end_at)::TEXT 
       )
   )
   AND pool.pools_allow_submission = TRUE THEN

        SELECT ARRAY_AGG(jsonb_build_object(
            'pools_question_id', pqt.pools_question_id,
            'question_data', jsonb_build_object(
                'questions_id', qt.questions_id,
                'questions_image', qt.questions_image,
                'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale))
            ),
            'options_data', (
                SELECT jsonb_agg(option_data)
                FROM get_pool_question_options(p_country, p_locale, p_gender, p_age, p_user_id, qt.questions_id, qtt.question_type_local_identity) AS option_data
            ),
            'question_time_data', jsonb_build_object(
                'question_time_id', qtit.question_time_id,
                'question_time_value', qtit.question_time_value
            ),
            'question_type_data', jsonb_build_object(
                'question_type_id', qtt.question_type_id,
                'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale)),
                'question_type_local_identity', qtt.question_type_local_identity
            ),
            -- Time taken by this user for this question (null if not yet submitted)
            'question_time', (
                SELECT tracker.question_tracker_time_taken
                FROM question_tracker_table tracker
                JOIN pools_question_table pq ON pq.pools_question_id = tracker.pools_question_id
                WHERE pq.questions_id = qt.questions_id
                  AND pq.pools_id = p_pool_id
                  AND tracker.users_id = p_user_id
            ),
            -- Graded status for this question (null if not yet submitted)
            'question_status', (
                SELECT tracker.question_tracker_question_status
                FROM question_tracker_table tracker
                JOIN pools_question_table pq ON pq.pools_question_id = tracker.pools_question_id
                WHERE pq.questions_id = qt.questions_id
                  AND pq.pools_id = p_pool_id
                  AND tracker.users_id = p_user_id
            ),
            -- Options this user selected, resolved to locale display labels (null if not yet submitted)
            'options_selected', (
                SELECT array_agg(
                    (SELECT translation FROM translate(ot.options_identity, p_locale))
                    ORDER BY ot.options_id
                )
                FROM question_tracker_table tracker
                JOIN pools_question_table pq   ON pq.pools_question_id   = tracker.pools_question_id
                JOIN option_tracker_table ott  ON ott.question_tracker_id = tracker.question_tracker_id
                JOIN options_table ot          ON ot.options_id           = ott.options_id
                WHERE pq.questions_id  = qt.questions_id
                  AND pq.pools_id      = p_pool_id
                  AND tracker.users_id = p_user_id
            )
        )) INTO questions 
        FROM pools_question_table pqt 
        LEFT JOIN questions_table qt      ON pqt.questions_id     = qt.questions_id
        LEFT JOIN question_type_table qtt ON qt.question_type_id  = qtt.question_type_id
        LEFT JOIN question_time_table qtit ON qt.question_time_id = qtit.question_time_id
        WHERE pqt.pools_id = p_pool_id;
       
        -- Check if questions were found
        IF questions IS NOT NULL AND array_length(questions, 1) > 0 THEN 
            result := jsonb_set(result, '{status}', '"Pool.allowed"');
            result := jsonb_set(result, '{pools_quiz}', to_jsonb(pool));
            result := jsonb_set(result, '{pools_question}', to_jsonb(questions));
        ELSE 
            result := jsonb_set(result, '{status}', '"Pool.empty"');
        END IF;
    ELSE
        result := jsonb_set(result, '{status}', '"Pool.not_allowed"');
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{status}', '"Pool.error"');
        result := jsonb_set(result, '{error}', to_jsonb('Error: ' || SQLERRM));
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.grade_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    pool_data RECORD;
BEGIN

    -- ── [1] Lock pool row and load state ──────────────────────────────────────
    SELECT * INTO pool_data
    FROM pools_table
    WHERE pools_id = p_pool_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    -- ── [2] Guard: pool must be closed, ended, and not yet graded ─────────────
    IF pool_data.pools_status           <> 'Pools.closed'       OR
       pool_data.pools_allow_submission <> FALSE                 OR
       pool_data.pools_job              <> 'PoolJob.pool_ended'  OR
       pool_data.pools_graded_at        IS NOT NULL
    THEN
        RETURN;
    END IF;

    -- ── [3] Grade all members in one set-based UPDATE ─────────────────────────
    --
    -- FIX: Added pools_id to both SELECT and GROUP BY in the subquery.
    --
    -- Without pools_id in GROUP BY, a user who is a member of multiple pools
    -- would have their tracker rows merged across all pools — producing wrong
    -- counts. More critically, the subquery was only joined back on users_id,
    -- meaning a user's score from a *different* pool could match and overwrite
    -- the target pool's member row.
    --
    -- With pools_id included:
    --   • Aggregation is scoped strictly to this pool's questions.
    --   • The WHERE pmt_inner.pools_id = p_pool_id already filters to the
    --     right members, but GROUP BY pmt_inner.pools_id, pmt_inner.users_id
    --     makes the scope explicit and safe.
    --   • The UPDATE join now matches on BOTH pools_id AND users_id — no
    --     cross-pool bleed is possible.
    --
    -- LEFT JOIN from pools_members_table ensures members who submitted
    -- nothing still get 0/0 rather than being skipped.
    --
    -- COALESCE handles members with no tracker rows (NULL from LEFT JOIN agg).
    UPDATE pools_members_table pmt
    SET
        pools_completed_question_tracker_size = grades.questions_completed,
        pools_completed_question_tracker_time = grades.total_time_taken
    FROM (
        SELECT
            pmt_inner.pools_id,                          -- ← ADDED
            pmt_inner.users_id,
            COALESCE(SUM(
                CASE WHEN qtt.question_tracker_question_status = 'Question.completed'
                     THEN 1 ELSE 0 END
            ), 0) AS questions_completed,
            COALESCE(SUM(qtt.question_tracker_time_taken), 0) AS total_time_taken
        FROM pools_members_table pmt_inner
        LEFT JOIN pools_question_table pqt
            ON pqt.pools_id = pmt_inner.pools_id
        LEFT JOIN question_tracker_table qtt
            ON qtt.pools_question_id = pqt.pools_question_id
           AND qtt.users_id          = pmt_inner.users_id
        WHERE pmt_inner.pools_id = p_pool_id
        GROUP BY pmt_inner.pools_id, pmt_inner.users_id  -- ← ADDED pools_id
    ) grades
    WHERE pmt.pools_id = p_pool_id
      AND pmt.users_id = grades.users_id;

    -- ── [4] Mark pool as graded ───────────────────────────────────────────────
    UPDATE pools_table
    SET pools_graded_at = clock_timestamp()
    WHERE pools_id = p_pool_id;

END;
$function$;

CREATE OR REPLACE FUNCTION public.update_pool_status(p_pools_id uuid, p_previous_task text DEFAULT NULL::text, p_public boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    pool_record      JSONB;
    challenge_record JSONB;
    members_count    INT;
    config           JSONB;
    api_url          TEXT;
    bearer_token     TEXT;
    duration         INT := 0;
    difference       INT := 0;
    req_id           TEXT;
    task             TEXT;
    jobEndTime       TIMESTAMP WITH TIME ZONE;
    executionTime    TIMESTAMP WITH TIME ZONE;
    schedule_time    TIMESTAMP WITH TIME ZONE;
BEGIN
    config       := get_platform_config();
    bearer_token := config->>'scheduler_bearer_token';
    api_url      := config->>'scheduler_api_url';

    -- FOR UPDATE on the initial fetch serializes concurrent scheduler firings
    -- for the same pool. Without this, two simultaneous invocations both read
    -- the same pools_job, both pass the guard check below, and both proceed —
    -- causing double transitions (e.g. two start_pools_quiz calls).
    SELECT row_to_json(pt) INTO pool_record
    FROM pools_table pt
    WHERE pt.pools_id = p_pools_id
    FOR UPDATE;

    IF pool_record IS NULL
      OR (
        (pool_record->>'pools_job')::TEXT <> p_previous_task
        AND p_previous_task IS NOT NULL
      )
    THEN
        RETURN;
    END IF;

    SELECT row_to_json(ct) INTO challenge_record
    FROM challenge_table ct
    WHERE ct.challenge_id = (pool_record->>'challenge_id')::UUID;

    IF challenge_record IS NULL THEN
        RETURN;
    END IF;

    SELECT COUNT(pmt.users_id) INTO members_count
    FROM pools_members_table pmt
    WHERE pmt.pools_id = (pool_record->>'pools_id')::UUID;

    -- ── Determine next task ───────────────────────────────────────────────────
    IF p_previous_task IS NULL THEN

        IF p_public = TRUE THEN
            task     := 'PoolJob.waiting';
            duration := (challenge_record->>'challenge_waiting_time')::INT;
        ELSE
            schedule_time := (pool_record->>'pools_starting_at')::TIMESTAMPTZ;
            IF schedule_time IS NOT NULL AND schedule_time > NOW() THEN
                task     := 'PoolJob.schedule';
                duration := EXTRACT(EPOCH FROM (schedule_time - NOW()));
            END IF;
        END IF;

    ELSIF p_previous_task = 'PoolJob.waiting' THEN

        IF (pool_record->>'pools_status')::TEXT = 'Pools.sealed'
          OR members_count >= (challenge_record->>'challenge_min_participants')::INT
        THEN
            PERFORM start_pools_quiz((pool_record->>'pools_id')::UUID);
            task     := 'PoolJob.start_pool';
            duration := (challenge_record->>'challenge_starting_time')::INT;
        ELSE
            PERFORM delete_pool_quiz((pool_record->>'pools_id')::UUID);
            RETURN;
        END IF;

    ELSIF p_previous_task = 'PoolJob.start_pool' THEN

        task       := 'PoolJob.pool_period';
        difference := GREATEST(0, EXTRACT(EPOCH FROM (
            NOW() - (pool_record->>'pools_job_end_at')::TIMESTAMPTZ
        )));

        SELECT pt.pools_duration INTO duration
        FROM pools_table pt
        WHERE pt.pools_id = (pool_record->>'pools_id')::UUID;

        duration := (challenge_record->>'challenge_overhead_time')::INT
                  + duration
                  - difference;

    ELSIF p_previous_task = 'PoolJob.pool_period' THEN

        PERFORM record_pool((pool_record->>'pools_id')::UUID);
        RETURN;

    END IF;

    IF duration IS NULL OR duration <= 0 THEN
        PERFORM delete_pool_quiz((pool_record->>'pools_id')::UUID);
        RETURN;
    END IF;

    jobEndTime    := clock_timestamp() + (duration * INTERVAL '1 second');
    executionTime := jobEndTime;

    UPDATE pools_table
    SET pools_job        = task,
        pools_job_end_at = jobEndTime
    WHERE pools_id = p_pools_id;

    SELECT net.http_post(
        url     := api_url,
        headers := jsonb_build_object(
            'Authorization', bearer_token,
            'Content-Type',  'application/json'
        ),
        body    := jsonb_build_object(
            'record', jsonb_build_object(
                'pools_id',          (pool_record->>'pools_id')::UUID,
                'utc_execution_time', executionTime,
                'task',              task
            )
        )
    ) INTO req_id;

    RAISE NOTICE 'HTTP request sent with req_id: %', req_id;

EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'update_pool_status error for pool %: %', p_pools_id, SQLERRM;
END;
$function$;

DROP TRIGGER IF EXISTS quiz_start_full_pool ON public.pools_table;
DROP FUNCTION IF EXISTS public.quiz_start_full_pool();
DROP FUNCTION IF EXISTS public.quiz_sweep_overdue_pools();
REVOKE EXECUTE ON FUNCTION public.update_pool_status(uuid, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.update_pool_status(uuid, text, boolean) TO service_role;
COMMIT;
