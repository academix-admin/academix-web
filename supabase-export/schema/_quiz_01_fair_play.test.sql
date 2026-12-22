-- _quiz_01 TEST (dry run, as the owner): creates everything inside a transaction, re-grades the
-- most recent finished pool with answers by the server's clock, checks the guards, then raises
-- DRYRUN_OK so nothing is kept. No schedule is sent (no pool is sealed here).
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
           AND NOW() >= (pool.pools_job_end_at)::TIMESTAMPTZ  -- _quiz_01: was a text comparison
       )
   )
   AND pool.pools_allow_submission = TRUE
   -- _quiz_01: only the pool's members see its questions (anyone signed in could, by pool id).
   AND EXISTS (
       SELECT 1 FROM pools_members_table pmt
       WHERE pmt.pools_id = p_pool_id AND pmt.users_id = p_user_id
   ) THEN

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
    v_play_open TIMESTAMPTZ;  -- _quiz_01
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

    -- ── [3b] _quiz_01: the time that breaks ties, by the server's clock ──────────
    -- From the moment play opened (the start plus the challenge's starting countdown) to when the
    -- server received the member's last answer. The phone's own per-question times could be sent
    -- as anything, and ties on right answers (and their prizes) were decided by them.
    SELECT pt.pools_starting_at::TIMESTAMPTZ
           + make_interval(secs => COALESCE(ct.challenge_starting_time, 0))
    INTO v_play_open
    FROM pools_table pt
    JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
    WHERE pt.pools_id = p_pool_id;

    IF v_play_open IS NOT NULL THEN
        UPDATE pools_members_table pmt
        SET pools_completed_question_tracker_time = timing.seconds
        FROM (
            SELECT qtt.users_id,
                   GREATEST(0, EXTRACT(EPOCH FROM (
                       MAX(qtt.question_tracker_created_at::TIMESTAMPTZ) - v_play_open
                   )))::NUMERIC AS seconds
            FROM pools_question_table pqt
            JOIN question_tracker_table qtt ON qtt.pools_question_id = pqt.pools_question_id
            WHERE pqt.pools_id = p_pool_id
            GROUP BY qtt.users_id
        ) timing
        WHERE pmt.pools_id = p_pool_id
          AND pmt.users_id = timing.users_id;
    END IF;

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
            -- _quiz_01: start_pools_quiz returns 0 when it could not start the quiz (no fair question
            -- set, or the entry charge failed). It went on to "starting" and "in play" anyway, with
            -- the pool still open: players saw it in play and could never play. Return every entry.
            IF COALESCE(start_pools_quiz((pool_record->>'pools_id')::UUID), 0) <= 0 THEN
                PERFORM delete_pool_quiz((pool_record->>'pools_id')::UUID);
                RETURN;
            END IF;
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

CREATE OR REPLACE FUNCTION public.quiz_start_full_pool()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_01: a pool that fills starts in 5 seconds instead of waiting out the rest of its waiting
-- time. It brings the waiting step's end forward and schedules the step again; the scheduler names
-- every schedule uniquely (and runs anything due within a minute directly), and update_pool_status
-- ignores a firing whose step has already moved on, so the original firing later does nothing.
DECLARE
    config JSONB;
    v_at   TIMESTAMPTZ := clock_timestamp() + INTERVAL '5 seconds';
BEGIN
    IF NEW.pools_job IS DISTINCT FROM 'PoolJob.waiting'
       OR NEW.pools_job_end_at IS NULL
       OR NEW.pools_job_end_at::TIMESTAMPTZ <= v_at THEN
        RETURN NULL;
    END IF;

    UPDATE pools_table
    SET pools_job_end_at = v_at
    WHERE pools_id = NEW.pools_id
      AND pools_job = 'PoolJob.waiting';

    config := get_platform_config();
    PERFORM net.http_post(
        url     := config->>'scheduler_api_url',
        headers := jsonb_build_object(
            'Authorization', config->>'scheduler_bearer_token',
            'Content-Type',  'application/json'
        ),
        body    := jsonb_build_object(
            'record', jsonb_build_object(
                'pools_id',           NEW.pools_id,
                'utc_execution_time', v_at,
                'task',               'PoolJob.waiting'
            )
        )
    );
    RETURN NULL;
EXCEPTION WHEN OTHERS THEN
    -- Never block a join: if this fails, the pool starts at its usual time.
    RAISE WARNING 'quiz_start_full_pool for pool %: %', NEW.pools_id, SQLERRM;
    RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS quiz_start_full_pool ON public.pools_table;
CREATE TRIGGER quiz_start_full_pool
AFTER UPDATE OF pools_status ON public.pools_table
FOR EACH ROW
WHEN (OLD.pools_status = 'Pools.open' AND NEW.pools_status = 'Pools.sealed')
EXECUTE FUNCTION public.quiz_start_full_pool();
REVOKE EXECUTE ON FUNCTION public.quiz_start_full_pool() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.quiz_sweep_overdue_pools()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_01: moves on a pool whose step is over by more than 90 seconds. The external scheduler
-- fires each step once; if that step failed (update_pool_status swallows the error and rolls back),
-- nothing fired again and the pool stayed "in play" or "starting" for ever. Safe to run any time:
-- update_pool_status locks the pool and ignores a step that has already moved on.
DECLARE
    r RECORD;
    n INT := 0;
BEGIN
    FOR r IN
        SELECT pools_id, pools_job
        FROM pools_table
        WHERE pools_job IN ('PoolJob.waiting', 'PoolJob.start_pool', 'PoolJob.pool_period')
          AND pools_status <> 'Pools.closed'   -- settled already (one March 2026 pool kept a stale step)
          AND pools_job_end_at::TIMESTAMPTZ < NOW() - INTERVAL '90 seconds'
        ORDER BY pools_job_end_at
        LIMIT 50
    LOOP
        PERFORM update_pool_status(r.pools_id, r.pools_job);
        n := n + 1;
    END LOOP;
    RETURN n;
END;
$function$;

DO $test$
DECLARE
  v_pool UUID;
  v_before JSONB;
  v_after JSONB;
  v_outsider UUID;
  v_res JSONB;
BEGIN
  -- The latest graded pool with at least one answer.
  SELECT p.pools_id INTO v_pool
  FROM pools_table p
  WHERE p.pools_graded_at IS NOT NULL AND p.pools_starting_at IS NOT NULL
    AND EXISTS (SELECT 1 FROM pools_question_table pqt JOIN question_tracker_table qtt
                ON qtt.pools_question_id = pqt.pools_question_id WHERE pqt.pools_id = p.pools_id)
  ORDER BY p.pools_graded_at DESC LIMIT 1;
  IF v_pool IS NULL THEN RAISE EXCEPTION 'TEST: no graded pool with answers'; END IF;

  SELECT jsonb_agg(jsonb_build_object('u', users_id, 'size', pools_completed_question_tracker_size,
         't', pools_completed_question_tracker_time) ORDER BY users_id) INTO v_before
  FROM pools_members_table WHERE pools_id = v_pool;

  UPDATE pools_table SET pools_graded_at = NULL, pools_ranked_at = NULL WHERE pools_id = v_pool;
  PERFORM grade_pool_quiz(v_pool);

  SELECT jsonb_agg(jsonb_build_object('u', users_id, 'size', pools_completed_question_tracker_size,
         't', round(pools_completed_question_tracker_time, 2)) ORDER BY users_id) INTO v_after
  FROM pools_members_table WHERE pools_id = v_pool;

  -- Right answers are unchanged; only the time is the server's.
  IF (SELECT bool_or((a->>'size') IS DISTINCT FROM (b->>'size'))
      FROM jsonb_array_elements(v_before) WITH ORDINALITY x(a, i)
      JOIN jsonb_array_elements(v_after) WITH ORDINALITY y(b, j) ON i = j) THEN
    RAISE EXCEPTION 'TEST: right answers changed: % -> %', v_before, v_after;
  END IF;

  -- A signed-in non-member gets no questions and cannot answer.
  SELECT u.users_id INTO v_outsider FROM users_table u
  WHERE NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = v_pool AND m.users_id = u.users_id)
  LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_outsider, 'role', 'authenticated')::text, true);
  v_res := authorized_quiz_pool_questions('en', v_pool);
  IF v_res->>'status' <> 'Pool.not_allowed' THEN RAISE EXCEPTION 'TEST: outsider got %', v_res->>'status'; END IF;
  v_res := submit_question_tracker('en', jsonb_build_object(
      'pools_question_id', (SELECT pools_question_id FROM pools_question_table WHERE pools_id = v_pool LIMIT 1),
      'time_taken', 1, 'option_data', jsonb_build_array(jsonb_build_object('options_id', gen_random_uuid(), 'options_identity', 'x'))));
  IF v_res->>'status' NOT IN ('Submission.no_active', 'Submission.error') THEN RAISE EXCEPTION 'TEST: outsider submit %', v_res->>'status'; END IF;

  -- The sweeper and the trigger exist.
  IF to_regprocedure('public.quiz_sweep_overdue_pools()') IS NULL THEN RAISE EXCEPTION 'TEST: no sweeper'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'quiz_start_full_pool') THEN RAISE EXCEPTION 'TEST: no trigger'; END IF;

  RAISE EXCEPTION 'DRYRUN_OK pool=% before=% after=%', v_pool, v_before, v_after;
END
$test$;
ROLLBACK;
