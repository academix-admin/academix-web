BEGIN;

DROP INDEX IF EXISTS public.idx_unique_open_pool_per_topic_challenge_in_locale;
CREATE UNIQUE INDEX idx_unique_open_pool_per_topic_challenge_in_locale ON public.pools_table (topics_id, challenge_id, pools_locale)
  WHERE pools_status = 'Pools.open' AND pools_starting_at IS NULL;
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
    game_day         DATE;  -- _games_01b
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
            -- _games_01: a scheduled game (a start time in the future) waits until its start time.
            schedule_time := (pool_record->>'pools_starting_at')::TIMESTAMPTZ;
            IF schedule_time IS NOT NULL AND schedule_time > NOW() + INTERVAL '5 seconds' THEN
                duration := CEIL(EXTRACT(EPOCH FROM (schedule_time - NOW())))::INT;
            END IF;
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
                PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);  -- _quiz_02
                RETURN;
            END IF;
            task     := 'PoolJob.start_pool';
            duration := (challenge_record->>'challenge_starting_time')::INT;
        ELSE
            -- _quiz_02: not enough players. Cancelled, entries returned, players told.
            PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);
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
        PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);  -- _quiz_02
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
    -- _games_01b: a full pool of a scheduled game waits for its start (other pools of the game may still fill).
    IF NEW.pools_starting_at IS NOT NULL AND NEW.pools_starting_at::timestamptz > clock_timestamp() THEN
        -- _games_02: open a sibling pool for the same start (parallel scheduled pools), linked to the day's game.
        DECLARE v_sibling uuid; v_day date;
        BEGIN
            SELECT game_date INTO v_day FROM scheduled_game_pool_table WHERE pools_id = NEW.pools_id;
            IF NOT EXISTS (SELECT 1 FROM pools_table WHERE topics_id = NEW.topics_id AND challenge_id = NEW.challenge_id
                             AND pools_locale = NEW.pools_locale AND pools_starting_at = NEW.pools_starting_at AND pools_status = 'Pools.open') THEN
                INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_starting_at)
                VALUES (NEW.topics_id, NEW.challenge_id, NEW.pools_locale, NEW.pools_starting_at) RETURNING pools_id INTO v_sibling;
                IF v_day IS NOT NULL THEN
                    INSERT INTO scheduled_game_pool_table (game_date, pools_id) VALUES (v_day, v_sibling) ON CONFLICT DO NOTHING;
                END IF;
            END IF;
        END;
        RETURN NULL;
    END IF;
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

CREATE OR REPLACE FUNCTION public.create_or_join_public_quiz_pool(p_user_id uuid, p_topic_id uuid, p_challenge_id uuid, p_locale text, p_country text, p_gender text, p_age text, p_pool_id uuid DEFAULT NULL::uuid, p_redeem_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    result               JSONB := '{"status": null, "quiz_pool": null, "transaction_details": null, "error": null, "called": "116"}';
    pool_end_at          TIMESTAMP WITH TIME ZONE;
    pool_job             TEXT;
    question_count       INT;
    min_participants     INT;
    max_participants     INT;
    current_member_count INT;
    topic_questions_id   UUID[];
    member_pool          JSONB;
    payment_data         JSONB;
    u_pools_id           UUID;
    u_topics_id          UUID;
    u_pools_job          TEXT;
    u_pools_visible      BOOLEAN;
    join_pool            JSONB;
    open_pool            JSONB;
    transaction_details  JSONB;
    active_pool          JSONB;
    found_duplicate      INT;
    game_checker         TEXT;
    check_out            BOOLEAN := TRUE;
    advisory_lock_key    BIGINT;
    new_member_count     INT;
    is_commit_user       BOOLEAN;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;

    -- =========================================================================
    -- COMMIT USER PATH (p_pool_id IS NOT NULL)
    -- Only commit users (those given a specific pool_id to join) enter here.
    -- They must NEVER create a new pool under any circumstance.
    -- Advisory lock scoped to the specific pool_id only.
    -- Strict early exit if pool is gone — deleted pools return an error.
    -- =========================================================================
    IF p_pool_id IS NOT NULL THEN

        is_commit_user := TRUE;

        advisory_lock_key := ('x' || substring(
            md5(p_pool_id::text) from 1 for 15
        ))::bit(60)::bigint;
        PERFORM pg_advisory_xact_lock(advisory_lock_key);

        -- Check if already in a pool.
        -- Includes sealed so users in a just-sealed pool are correctly detected.
        SELECT jsonb_build_object(
            'pools_details',   row_to_json(pt.*),
            'members_details', row_to_json(pmt.*)
        ) INTO member_pool
        FROM pools_members_table pmt
        LEFT JOIN pools_table pt ON pmt.pools_id = pt.pools_id
        WHERE pmt.users_id = p_user_id
          AND pt.pools_status IN ('Pools.open', 'Pools.sealed', 'Pools.active')
        FOR UPDATE OF pmt;

        IF member_pool IS NULL THEN

            -- Fetch the exact target pool under lock.
            -- Commit users can join open OR sealed pools (sealed = full but
            -- waiting for update_pool_status to transition it to active).
            -- If this returns NULL the pool was deleted by update_pool_status
            -- (insufficient members) or never existed — hard stop either way.
            SELECT
                row_to_json(pt.*),
                pt.pools_job,
                pt.pools_job_end_at
            INTO
                join_pool,
                pool_job,
                pool_end_at
            FROM pools_table pt
            WHERE pt.pools_id     = p_pool_id
              AND pt.pools_status IN ('Pools.open', 'Pools.sealed')
              AND pt.pools_locale = p_locale
              AND pt.pools_job    = 'PoolJob.waiting'
            FOR UPDATE;

            -- Pool not found — it was either deleted by update_pool_status
            -- (failed to meet min participants) or was never valid.
            -- Commit users must NEVER fall through to create a new pool.
            -- Return a clear error so the client can re-engage fresh.
            IF join_pool IS NULL THEN
                result := jsonb_set(result, '{status}', '"PoolStatus.pool_no_longer_available"', false);
                result := jsonb_set(result, '{error}', '"Pool has been removed or is no longer accepting members. Please start a new search."', false);
                RETURN result;
            END IF;

            -- Topic + challenge must match the pool the commit user was given
            IF (join_pool->>'topics_id')::UUID != p_topic_id
              OR (join_pool->>'challenge_id')::UUID != p_challenge_id THEN
                result := jsonb_set(result, '{status}', '"PoolStatus.invalid_pool"', false);
                result := jsonb_set(result, '{error}', '"Pool does not match topic and challenge"', false);
                RETURN result;
            END IF;

            -- Load challenge config
            SELECT
                ct.challenge_question_count,
                ct.challenge_min_participants,
                ct.challenge_max_participants,
                gmt.game_mode_checker
            INTO
                question_count,
                min_participants,
                max_participants,
                game_checker
            FROM challenge_table ct
            LEFT JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
            WHERE ct.challenge_id = p_challenge_id;

            -- Optimistic capacity check — definitive check happens later under
            -- pool-level FOR UPDATE when inserting the member row
            SELECT COUNT(*) INTO current_member_count
            FROM pools_members_table
            WHERE pools_id = p_pool_id;

            IF current_member_count >= max_participants THEN
                result := jsonb_set(result, '{status}', '"PoolStatus.pool_full"', false);
                result := jsonb_set(result, '{error}',
                    to_jsonb(format('Pool has reached maximum capacity of %s participants', max_participants)),
                    false);
                RETURN result;
            END IF;

        END IF; -- member_pool IS NULL (commit path)

    -- =========================================================================
    -- ENGAGE USER PATH (p_pool_id IS NULL)
    -- Only engage users enter here. They find an existing open pool or create
    -- one. They are the ONLY ones permitted to create a new pool.
    -- No advisory lock — concurrent INSERTs are safe via the unique partial
    -- index on (topics_id, challenge_id, pools_locale) WHERE status='Pools.open'.
    -- Sealed pools are NOT covered by the unique index so a new open pool
    -- can be created immediately after sealing without any wait.
    -- =========================================================================
    ELSE

        is_commit_user := FALSE;

        -- Check if already in a pool.
        -- Includes sealed so users in a just-sealed pool are correctly detected.
        SELECT jsonb_build_object(
            'pools_details',   row_to_json(pt.*),
            'members_details', row_to_json(pmt.*)
        ) INTO member_pool
        FROM pools_members_table pmt
        LEFT JOIN pools_table pt ON pmt.pools_id = pt.pools_id
        WHERE pmt.users_id = p_user_id
          AND pt.pools_status IN ('Pools.open', 'Pools.sealed', 'Pools.active')
        FOR UPDATE OF pmt;

        IF member_pool IS NOT NULL THEN
            IF (member_pool->'pools_details'->>'topics_id')::UUID = p_topic_id THEN
                result := jsonb_set(result, '{status}', '"PoolStatus.this_active"', false);
            ELSE
                result := jsonb_set(result, '{status}', '"PoolStatus.other_active"', false);
            END IF;
        END IF;

    END IF; -- p_pool_id IS NOT NULL

    -- =========================================================================
    -- SHARED PATH — runs for both engage and commit users not already in a pool
    -- =========================================================================
    IF member_pool IS NULL THEN

        -- Load challenge config (skipped for commit users who loaded it above)
        IF question_count IS NULL THEN
            SELECT
                ct.challenge_question_count,
                ct.challenge_min_participants,
                ct.challenge_max_participants,
                gmt.game_mode_checker
            INTO
                question_count,
                min_participants,
                max_participants,
                game_checker
            FROM challenge_table ct
            LEFT JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
            WHERE ct.challenge_id = p_challenge_id;
        END IF;

        -- Load questions
        IF question_count > 0 THEN
            SELECT ARRAY_AGG(questions_id) INTO topic_questions_id
            FROM (
                SELECT questions_id
                FROM get_accepted_questions(
                    p_user_id, p_topic_id, p_locale,
                    p_country, p_age, p_gender
                )
                LIMIT question_count::INT
            ) subquery;
        END IF;

        IF topic_questions_id IS NULL THEN
            result := jsonb_set(result, '{status}', '"PoolStatus.unavailable"', false);
            RETURN result;
        END IF;

        IF array_length(topic_questions_id, 1) <> question_count::INT THEN
            result := jsonb_set(result, '{status}', '"PoolStatus.insufficient_questions"', false);
            RETURN result;
        END IF;

        -- Process payment
        SELECT * INTO payment_data
        FROM charge_user_quiz_pool(
            p_user_id, p_challenge_id, p_locale,
            p_country, p_gender, p_age, p_redeem_code
        );

        -- Payment failed
        IF NOT (
            (payment_data->>'status')::TEXT = 'Payment.success'
            AND (
                (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
                OR (payment_data->>'redeemable_id')::UUID IS NOT NULL
            )
        ) THEN
            result := jsonb_set(result, '{status}', to_jsonb((payment_data->>'status')), false);
            IF (payment_data->>'error')::TEXT IS NOT NULL THEN
                result := jsonb_set(result, '{error}', to_jsonb((payment_data->>'error')), false);
            END IF;
            IF (payment_data->>'called')::TEXT IS NOT NULL THEN
                result := jsonb_set(result, '{called}', to_jsonb((payment_data->'called')), false);
            END IF;
            RETURN result;
        END IF;

        -- ── Engage user: find or create pool ─────────────────────────────────
        -- ONLY engage users (is_commit_user = FALSE) are allowed to create pools.
        -- Commit users skip this entire block — their join_pool was already
        -- validated above and will be used directly when setting u_pools_id.
        IF NOT is_commit_user THEN

            BEGIN
                -- Attempt to INSERT a new open pool.
                -- Unique partial index covers only status='Pools.open' so:
                --   - If no open pool exists → INSERT succeeds → this user
                --     owns the new pool
                --   - If an open pool exists → unique_violation → fall into
                --     EXCEPTION block to join the existing pool
                --   - If only a sealed pool exists → INSERT succeeds because
                --     sealed is NOT covered by the unique index → new open
                --     pool created immediately, no wait
                INSERT INTO pools_table (topics_id, challenge_id, pools_locale)
                VALUES (p_topic_id, p_challenge_id, p_locale)
                RETURNING row_to_json(pools_table.*) INTO open_pool;

                check_out := FALSE;
                result := jsonb_set(result, '{status}', '"PoolStatus.engaged"', false);

            EXCEPTION WHEN unique_violation THEN

                -- An open pool exists — fetch it under FOR UPDATE.
                -- Include sealed in case it transitioned between our INSERT
                -- attempt and this read — we still want to join it if there
                -- is room, and the definitive capacity check below handles
                -- the full case correctly.
                SELECT row_to_json(p.*) INTO open_pool
                FROM pools_table p
                WHERE p.topics_id    = p_topic_id
                  AND p.challenge_id = p_challenge_id
                  AND p.pools_locale = p_locale
                  AND p.pools_status IN ('Pools.open', 'Pools.sealed')
                  AND p.pools_starting_at IS NULL   -- _games_02: normal pools; a scheduled one is joined by its id
                FOR UPDATE;

                -- Pool disappeared between INSERT conflict and this SELECT.
                -- Sealed → deleted by update_pool_status, or race with another
                -- transaction. Refund and tell client to retry — next call
                -- will INSERT a fresh pool successfully.
                IF open_pool IS NULL THEN
                    result := jsonb_set(result, '{status}', '"PoolStatus.pool_no_longer_available"', false);
                    result := jsonb_set(result, '{error}', '"Pool just closed — please retry"', false);
                    IF (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL THEN
                        DELETE FROM transaction_table
                        WHERE transaction_id = (payment_data->'transaction_details'->>'transaction_id')::UUID;
                    END IF;
                    IF (payment_data->>'redeemable_id')::UUID IS NOT NULL THEN
                        DELETE FROM redeemable_table
                        WHERE redeemable_id = (payment_data->>'redeemable_id')::UUID;
                    END IF;
                    RETURN result;
                END IF;

                result := jsonb_set(result, '{status}', '"PoolStatus.engaged"', false);

            END; -- BEGIN...EXCEPTION block

        ELSE

            -- ── Commit user post-payment pool re-validation ───────────────────
            -- Payment succeeded but we must re-confirm the pool still exists
            -- under lock before proceeding. update_pool_status may have deleted
            -- the pool (insufficient members) in the window between the
            -- top-of-function validation and payment completion.
            --
            -- FIX: Use p_pool_id (the original parameter) not join_pool->>'pools_id'.
            -- join_pool may be NULL here if member_pool was non-NULL earlier and
            -- the top block was skipped — reading join_pool->>'pools_id' when
            -- join_pool is NULL produces NULL, the WHERE matches nothing, and
            -- join_pool stays NULL, causing a false pool_no_longer_available
            -- error and refund for a pool that still exists.
            -- p_pool_id is always the correct authoritative value in this path.
            SELECT row_to_json(pt.*) INTO join_pool
            FROM pools_table pt
            WHERE pt.pools_id     = p_pool_id
              AND pt.pools_status IN ('Pools.open', 'Pools.sealed')
              AND pt.pools_job    = 'PoolJob.waiting'
            FOR UPDATE;

            -- Pool was deleted by update_pool_status between our initial check
            -- and now — refund and return a clear error.
            -- Commit users must NEVER fall through to pool creation.
            IF join_pool IS NULL THEN
                result := jsonb_set(result, '{status}', '"PoolStatus.pool_no_longer_available"', false);
                result := jsonb_set(result, '{error}', '"Pool was removed before you could join. Please start a new search."', false);
                IF (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL THEN
                    DELETE FROM transaction_table
                    WHERE transaction_id = (payment_data->'transaction_details'->>'transaction_id')::UUID;
                END IF;
                IF (payment_data->>'redeemable_id')::UUID IS NOT NULL THEN
                    DELETE FROM redeemable_table
                    WHERE redeemable_id = (payment_data->>'redeemable_id')::UUID;
                END IF;
                RETURN result;
            END IF;

            result := jsonb_set(result, '{status}', '"PoolStatus.engaged"', false);

        END IF; -- NOT is_commit_user

        -- Set u_pools_id from whichever pool source applied
        IF join_pool IS NOT NULL THEN
            u_pools_id      := (join_pool->>'pools_id')::UUID;
            u_topics_id     := (join_pool->>'topics_id')::UUID;
            u_pools_job     := (join_pool->>'pools_job')::TEXT;
            u_pools_visible := (join_pool->>'pools_visible')::BOOLEAN;
        ELSIF open_pool IS NOT NULL THEN
            u_pools_id      := (open_pool->>'pools_id')::UUID;
            u_topics_id     := (open_pool->>'topics_id')::UUID;
            u_pools_job     := (open_pool->>'pools_job')::TEXT;
            u_pools_visible := (open_pool->>'pools_visible')::BOOLEAN;
        END IF;

    END IF; -- member_pool IS NULL

    -- =========================================================================
    -- INSERT USER INTO POOL
    -- Definitive capacity check under pool-level FOR UPDATE lock.
    -- This is the single authoritative gate — all earlier checks are
    -- optimistic fast-exits. Only this one guarantees correctness.
    --
    -- KEY MECHANIC — pool sealing:
    -- After a successful member insert, we recount members. If the new
    -- count equals max_participants, we seal the pool atomically by setting
    -- pools_status = 'Pools.sealed'. This lifts the unique partial index
    -- constraint (which only covers pools_status = 'Pools.open'), allowing
    -- the very next engage user to INSERT a brand new open pool immediately
    -- without waiting for update_pool_status to run.
    -- =========================================================================
    IF u_pools_id IS NOT NULL AND u_topics_id = p_topic_id AND payment_data IS NOT NULL THEN

        -- Acquire pool-level row lock — serializes all concurrent joiners
        -- for this specific pool at this point
        PERFORM 1 FROM pools_table
        WHERE pools_id = u_pools_id
        FOR UPDATE;

        -- Definitive member count under lock — this is authoritative
        SELECT COUNT(*) INTO current_member_count
        FROM pools_members_table
        WHERE pools_id = u_pools_id;

        -- Pool is full — refund and exit.
        IF current_member_count >= max_participants THEN
            result := jsonb_set(result, '{status}', '"PoolStatus.pool_full"', false);
            result := jsonb_set(result, '{error}',
                to_jsonb(format('Pool has reached maximum capacity of %s participants', max_participants)),
                false);
            IF (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL THEN
                DELETE FROM transaction_table
                WHERE transaction_id = (payment_data->'transaction_details'->>'transaction_id')::UUID;
            END IF;
            IF (payment_data->>'redeemable_id')::UUID IS NOT NULL THEN
                DELETE FROM redeemable_table
                WHERE redeemable_id = (payment_data->>'redeemable_id')::UUID;
            END IF;
            RETURN result;
        END IF;

        -- Link redeem code to pool
        IF (payment_data->>'redeem_code_id')::UUID IS NOT NULL THEN
            UPDATE redeem_code_table
            SET pools_id = u_pools_id
            WHERE redeem_code_id = (payment_data->>'redeem_code_id')::UUID;
        END IF;

        -- Link transaction to pool
        IF (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL THEN
            UPDATE transaction_table
            SET pools_id = u_pools_id
            WHERE transaction_id = (payment_data->'transaction_details'->>'transaction_id')::UUID;
        END IF;

        -- Insert member
        INSERT INTO pools_members_table (pools_id, users_id, transaction_id, redeemable_id)
        VALUES (
            u_pools_id,
            p_user_id,
            (payment_data->'transaction_details'->>'transaction_id')::UUID,
            (payment_data->>'redeemable_id')::UUID
        )
        ON CONFLICT (pools_id, users_id) DO NOTHING;

        GET DIAGNOSTICS found_duplicate = ROW_COUNT;

        -- Duplicate insert — user was already in this pool
        IF found_duplicate = 0 THEN
            IF (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL THEN
                DELETE FROM transaction_table
                WHERE transaction_id = (payment_data->'transaction_details'->>'transaction_id')::UUID;
            END IF;
            IF (payment_data->>'redeemable_id')::UUID IS NOT NULL THEN
                DELETE FROM redeemable_table
                WHERE redeemable_id = (payment_data->>'redeemable_id')::UUID;
            END IF;
            result := jsonb_set(result, '{status}', '"PoolStatus.duplicate"', false);
            RETURN result;
        END IF;

        -- Recount after successful insert — this is the authoritative count
        SELECT COUNT(*) INTO new_member_count
        FROM pools_members_table
        WHERE pools_id = u_pools_id;

        -- ── Pool sealing ──────────────────────────────────────────────────────
        -- Seal atomically the moment max is reached. The guard
        -- AND pools_status = 'Pools.open' prevents double-sealing.
        -- Once sealed, the unique partial index no longer applies and the
        -- next engage user's INSERT creates a fresh open pool immediately.
        IF new_member_count >= max_participants THEN
            UPDATE pools_table
            SET pools_status = 'Pools.sealed'
            WHERE pools_id      = u_pools_id
              AND pools_status  = 'Pools.open';
        END IF;

        -- Bulk insert questions for this user
        INSERT INTO pools_question_table (pools_id, questions_id, users_id)
        SELECT u_pools_id, unnest(topic_questions_id), p_user_id;

    END IF;

    -- =========================================================================
    -- FETCH ACTIVE POOL AND TRANSACTION FOR RESPONSE
    -- =========================================================================
    IF member_pool IS NOT NULL
      OR (u_pools_id IS NOT NULL AND u_topics_id IS NOT NULL AND payment_data IS NOT NULL)
    THEN

        SELECT * INTO active_pool
        FROM get_active_quiz(p_user_id, p_locale);

        IF active_pool IS NOT NULL THEN
            result := jsonb_set(result, '{quiz_pool}', active_pool, false);
        END IF;

        IF (member_pool->'members_details'->>'transaction_id')::UUID IS NOT NULL
          OR (payment_data->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
        THEN
            SELECT * INTO transaction_details
            FROM fetch_user_transaction_by_id(
                p_user_id, p_country, p_locale, p_gender, p_age,
                COALESCE(
                    (member_pool->'members_details'->>'transaction_id')::UUID,
                    (payment_data->'transaction_details'->>'transaction_id')::UUID
                )::UUID
            );

            IF transaction_details IS NOT NULL THEN
                result := jsonb_set(result, '{transaction_details}', transaction_details, false);
            END IF;
        END IF;

    END IF;

    RETURN result;

EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION '%', SQLERRM;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fetch_public_quizzes(p_locale text, p_type text, p_limit_by integer, p_after_quiz_topics jsonb, p_search_key text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid;
    p_country text;
    p_gender text;
    p_age text;
    sortID    TEXT;
    direction TEXT;
BEGIN

  -- [gate] identity + demographics via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    -- Extract cursor fields from the pagination JSONB object
    -- sortID: the last sort_created_id from the previous page (NULL on first page)
    -- direction: 'oldest' = descending order, 'latest' = ascending order
    sortID    := (p_after_quiz_topics->>'sort_id')::TEXT;
    direction := (p_after_quiz_topics->>'direction')::TEXT;

    RETURN QUERY
    WITH
    followed_creators AS (
        SELECT users_creator_id
        FROM users_followers_table
        WHERE users_id = p_user_id
    ),
    personalized_topic_ids AS (
        SELECT topics_id
        FROM personalized_table
        WHERE users_id = p_user_id
    ),

    enriched_pools AS (
        SELECT
            pt.pools_id,
            pt.pools_status,
            pt.pools_locale,
            pt.sort_created_id,
            pt.sort_updated_id,
            pt.pools_duration,
            pt.pools_starting_at,
            pt.pools_job,
            pt.pools_visible,
            pt.pools_auth,
            pt.pools_code,
            pt.challenge_id,
            pt.topics_id,
            pt.pools_job_end_at,
            tt.topics_created_at,
            tt.topics_updated_at,
            tt.sort_created_id      AS topics_sort_created_id,
            tt.sort_updated_id      AS topics_sort_updated_id,
            tt.topics_identity,
            tt.topics_visible       AS topic_visible,
            tt.topics_image,
            ct.challenge_identity,
            ct.challenge_development_charge,
            ct.challenge_price,
            ct.challenge_top_share,
            ct.challenge_mid_share,
            ct.challenge_bot_share,
            ct.challenge_min_participants,
            ct.challenge_max_participants,
            ct.challenge_question_count,
            tr_creator.creator_id,
            tr_identity.translated_identity,
            tr_status.status_translation,
            dc_lang.lang_ok,
            dc_country.country_ok,
            dc_gender.gender_ok,
            dc_age.age_ok,
            member_count.cnt        AS pools_members_count,
            member_count.user_is_member,
            (fc.users_creator_id IS NOT NULL) AS creator_is_followed,
            (pt2.topics_id IS NOT NULL)       AS topic_is_personalised
        FROM pools_table pt
        JOIN topics_table    tt ON tt.topics_id    = pt.topics_id
        JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id

        CROSS JOIN LATERAL (
            SELECT translation::uuid AS creator_id
            FROM translate(tt.topics_created_by, p_locale)
        ) tr_creator
        CROSS JOIN LATERAL (
            SELECT translation AS translated_identity
            FROM translate(tt.topics_identity, p_locale)
        ) tr_identity
        CROSS JOIN LATERAL (
            SELECT translation AS status_translation
            FROM translate(tt.approval_status, p_locale)
        ) tr_status
        CROSS JOIN LATERAL (
            SELECT value AS lang_ok
            FROM decontrol(tt.language_control, p_locale, p_locale)
        ) dc_lang
        CROSS JOIN LATERAL (
            SELECT value AS country_ok
            FROM decontrol(tt.country_control, p_country, p_locale)
        ) dc_country
        CROSS JOIN LATERAL (
            SELECT value AS gender_ok
            FROM decontrol(tt.gender_control, p_gender, p_locale)
        ) dc_gender
        CROSS JOIN LATERAL (
            SELECT value AS age_ok
            FROM decontrol(tt.age_control, p_age, p_locale)
        ) dc_age
        CROSS JOIN LATERAL (
            SELECT
                COUNT(pm.users_id)                                AS cnt,
                COALESCE(BOOL_OR(pm.users_id = p_user_id), false) AS user_is_member
            FROM pools_members_table pm
            WHERE pm.pools_id = pt.pools_id
        ) member_count

        LEFT JOIN followed_creators      fc  ON fc.users_creator_id = tr_creator.creator_id
        LEFT JOIN personalized_topic_ids pt2 ON pt2.topics_id       = tt.topics_id

        WHERE
            pt.pools_status    <> 'Pools.active'
            AND pt.pools_visible = true
            AND pt.pools_locale  = p_locale
            AND (pt.pools_starting_at IS NULL   -- _games_02: and scheduled pools still waiting for their start
                 OR (pt.pools_starting_at::timestamptz > NOW() AND pt.pools_job = 'PoolJob.waiting'))
            AND (pt.pools_job IS NULL
                OR (pt.pools_job <> 'PoolJob.cancelled'
                    AND pt.pools_job <> 'PoolJob.pool_ended'))

            -- Cursor pagination:
            -- NULL sortID means first page, no cursor filter needed
            -- 'oldest' (DESC): get rows BEFORE the last seen sort_created_id
            -- 'latest' (ASC) : get rows AFTER  the last seen sort_created_id
            AND (sortID IS NULL OR (
                (direction = 'oldest' AND pt.sort_created_id::TEXT < sortID)
                OR (direction = 'latest' AND pt.sort_created_id::TEXT > sortID)
            ))

            AND NOT member_count.user_is_member
            AND member_count.cnt < ct.challenge_max_participants
            AND (SELECT * FROM get_quiz_content_check(
                tr_creator.creator_id,
                p_user_id,
                tr_identity.translated_identity,
                dc_lang.lang_ok,
                dc_country.country_ok,
                dc_gender.gender_ok,
                dc_age.age_ok,
                tt.topics_visible,
                tr_status.status_translation
            )) = true
            AND (
                SELECT COUNT(*)
                FROM questions_table
                WHERE topics_id         = tt.topics_id
                  AND questions_visible = true
            ) >= ct.challenge_question_count
            AND (
                SELECT COUNT(*)
                FROM get_accepted_questions(
                    p_user_id, tt.topics_id, p_locale, p_country, p_age, p_gender
                )
            ) >= ct.challenge_question_count
            AND (p_type <> 'creator'      OR fc.users_creator_id IS NOT NULL)
            AND (p_type =  'creator'      OR fc.users_creator_id IS NULL)
            AND (p_type <> 'public'       OR pt2.topics_id IS NULL)
            AND (p_type <> 'personalized' OR pt2.topics_id IS NOT NULL)

            -- Search filter: only applied when p_search_key is provided
            -- translated_identity is already resolved via CROSS JOIN LATERAL above
            -- so this is a simple text comparison with no extra function call
            AND (
                p_search_key IS NULL
                OR tr_identity.translated_identity ILIKE '%' || p_search_key || '%'
            )

        -- Explicit branching avoids the dual-CASE NULL sort ambiguity:
        -- 'latest' pages forward in ASC order
        -- 'oldest' / NULL (default) pages forward in DESC order
        ORDER BY
            CASE
                WHEN direction = 'latest' THEN pt.sort_created_id::TEXT
                ELSE NULL
            END ASC NULLS LAST,
            CASE
                WHEN direction = 'oldest' OR direction IS NULL THEN pt.sort_created_id::TEXT
                ELSE NULL
            END DESC NULLS LAST

        LIMIT p_limit_by
    ),

    with_tracker AS (
        SELECT
            ep.*,
            (
                SELECT COUNT(qt.question_tracker_id)
                FROM question_tracker_table qt
                JOIN pools_question_table pq ON pq.pools_question_id = qt.pools_question_id
                WHERE pq.pools_id = ep.pools_id
                  AND qt.users_id = p_user_id
            ) AS question_tracker_count
        FROM enriched_pools ep
    )

    SELECT jsonb_build_object(
        'topics_id',             wt.topics_id,
        'topics_image',          wt.topics_image,
        'topics_created_at',     wt.topics_created_at,
        'topics_updated_at',     wt.topics_updated_at,
        'sort_created_id',       wt.topics_sort_created_id,
        'sort_updated_id',       wt.topics_sort_updated_id,
        'topics_identity',       wt.translated_identity,
        'pools_details', jsonb_build_object(
            'pools_id',          wt.pools_id,
            'pools_locale',      wt.pools_locale,
            'pools_status',      wt.pools_status,
            'sort_created_id',   wt.sort_created_id,
            'sort_updated_id',   wt.sort_updated_id,
            'pools_duration',    wt.pools_duration,
            'pools_starting_at', wt.pools_starting_at,
            'pools_job',         wt.pools_job,
            'pools_visible',     wt.pools_visible,
            'pools_auth',        wt.pools_auth,
            'pools_code',        wt.pools_code,
            'pools_job_end_at',  wt.pools_job_end_at,
            'challenge_details', jsonb_build_object(
                'challenge_id',                 wt.challenge_id,
                'challenge_identity',           (SELECT translation FROM translate(wt.challenge_identity, p_locale)),
                'challenge_development_charge', wt.challenge_development_charge,
                'challenge_price',              wt.challenge_price,
                'challenge_top_share',          wt.challenge_top_share,
                'challenge_mid_share',          wt.challenge_mid_share,
                'challenge_bot_share',          wt.challenge_bot_share,
                'challenge_min_participants',   wt.challenge_min_participants,
                'challenge_max_participants',   wt.challenge_max_participants,
                'challenge_question_count',     wt.challenge_question_count
            ),
            'pools_members_count',    wt.pools_members_count,
            'question_tracker_count', wt.question_tracker_count
        ),
        'creator_details',       get_user_fields(
            wt.creator_id,
            ARRAY['users_id', 'users_names', 'users_username', 'users_image']
        ),
        'creator_is_followed',   wt.creator_is_followed,
        'topic_is_personalised', wt.topic_is_personalised
    )
    FROM with_tracker wt;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_scheduled_game(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE g record;
BEGIN
  SELECT sg.*, p.pools_status, p.pools_job, c.challenge_price, c.challenge_min_participants, c.challenge_question_count, t.topics_identity
    INTO g FROM scheduled_game_table sg
    LEFT JOIN pools_table p ON p.pools_id = sg.pools_id
    JOIN challenge_table c ON c.challenge_id = sg.challenge_id
    JOIN topics_table t ON t.topics_id = sg.topics_id
   WHERE sg.starts_at > now() - INTERVAL '30 minutes'
   ORDER BY sg.starts_at LIMIT 1;
  IF g IS NULL THEN RETURN jsonb_build_object('status', 'Games.none'); END IF;
  RETURN jsonb_build_object('status', 'Games.ok',
    'starts_at', g.starts_at, 'topics_id', g.topics_id, 'challenge_id', g.challenge_id, 'pools_id', g.pools_id,
    'topic', coalesce(g.topics_identity->>p_locale, g.topics_identity->>'default', g.topics_identity->>'en'),
    'price', g.challenge_price, 'min_players', g.challenge_min_participants, 'questions', g.challenge_question_count,
    'pool_status', g.pools_status,
    'open_pools_id', (SELECT p.pools_id FROM scheduled_game_pool_table sp JOIN pools_table p ON p.pools_id = sp.pools_id
                       WHERE sp.game_date = g.game_date AND p.pools_status = 'Pools.open' AND p.pools_job = 'PoolJob.waiting'
                       ORDER BY p.pools_created_at LIMIT 1), 'started', g.pools_job IS DISTINCT FROM 'PoolJob.waiting',
    'players', (SELECT count(*) FROM pools_members_table m JOIN scheduled_game_pool_table sp ON sp.pools_id = m.pools_id WHERE sp.game_date = g.game_date),
    'games', (SELECT count(*) FROM scheduled_game_pool_table sp WHERE sp.game_date = g.game_date),
    'joined', EXISTS (SELECT 1 FROM pools_members_table m JOIN scheduled_game_pool_table sp ON sp.pools_id = m.pools_id WHERE sp.game_date = g.game_date AND m.users_id = auth.uid()));
END $function$;

DO $t$ DECLARE v_admin uuid; v_bt uuid; k int; r jsonb; v_topic uuid; v_sched uuid; v_normal uuid; v_n int; v_start timestamptz; v_sib uuid;
  v_mini uuid := '7832bc4f-7b50-46e5-9ec3-ef5684232e90'; v_tomorrow date := (now() AT TIME ZONE 'Africa/Lagos')::date + 1;
BEGIN
  UPDATE platform_config_table SET config_value = 'on' WHERE config_key = 'scheduled_games';
  SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('AAA Side by side test', 'general', 'adults', 'approved') RETURNING bank_topic_id INTO v_bt;
  FOR k IN 1..30 LOOP
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed)
    VALUES (v_bt, 'Side by side question ' || k || '?', '[{"text":"Right","correct":true},{"text":"W1","correct":false},{"text":"W2","correct":false},{"text":"W3","correct":false}]', true);
  END LOOP;
  PERFORM bank_publish(v_admin, v_bt);
  r := schedule_daily_game(v_tomorrow);
  IF r->>'status' <> 'Games.ok' THEN RAISE EXCEPTION 'TEST not scheduled: %', r; END IF;
  v_sched := (r->>'pools_id')::uuid; v_topic := (r->>'topics_id')::uuid; v_start := (r->>'starts_at')::timestamptz;
  -- a normal pool of the same topic and challenge now coexists, with its own 60 s wait
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale) VALUES (v_topic, v_mini, 'en') RETURNING pools_id INTO v_normal;
  SELECT EXTRACT(EPOCH FROM (pools_job_end_at::timestamptz - now()))::int INTO v_n FROM pools_table WHERE pools_id = v_normal;
  IF v_n NOT BETWEEN 55 AND 65 OR (SELECT pools_starting_at FROM pools_table WHERE pools_id = v_normal) IS NOT NULL THEN RAISE EXCEPTION 'TEST the normal pool inherited the schedule (% s)', v_n; END IF;
  -- still one normal open pool per topic: a second normal insert is refused
  BEGIN
    INSERT INTO pools_table (topics_id, challenge_id, pools_locale) VALUES (v_topic, v_mini, 'en');
    RAISE EXCEPTION 'TEST two normal open pools allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  -- the scheduled pool full: it waits for 8pm and opens a sibling for 8pm
  UPDATE pools_table SET pools_status = 'Pools.sealed' WHERE pools_id = v_sched;
  IF abs(EXTRACT(EPOCH FROM ((SELECT pools_job_end_at::timestamptz FROM pools_table WHERE pools_id = v_sched) - v_start))) > 5 THEN RAISE EXCEPTION 'TEST a full scheduled pool moved its start'; END IF;
  SELECT p.pools_id INTO v_sib FROM pools_table p WHERE p.topics_id = v_topic AND p.pools_starting_at::timestamptz = v_start AND p.pools_status = 'Pools.open';
  IF v_sib IS NULL THEN RAISE EXCEPTION 'TEST no sibling scheduled pool'; END IF;
  IF abs(EXTRACT(EPOCH FROM ((SELECT pools_job_end_at::timestamptz FROM pools_table WHERE pools_id = v_sib) - v_start))) > 5 THEN RAISE EXCEPTION 'TEST the sibling does not wait for 8pm'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  r := get_scheduled_game('en');
  IF (r->>'games')::int <> 2 OR (r->>'open_pools_id')::uuid <> v_sib THEN RAISE EXCEPTION 'TEST app read: %', r; END IF;
  -- a normal pool sealed still behaves as before (starts in about 5 s), beside the scheduled ones
  UPDATE pools_table SET pools_status = 'Pools.sealed' WHERE pools_id = v_normal;
  SELECT EXTRACT(EPOCH FROM (pools_job_end_at::timestamptz - now()))::int INTO v_n FROM pools_table WHERE pools_id = v_normal;
  IF v_n > 7 THEN RAISE EXCEPTION 'TEST a full normal pool did not start soon (% s)', v_n; END IF;
  RAISE EXCEPTION 'DRYRUN_OK normal and scheduled side by side; one normal open pool per topic; full scheduled pool waits and opens a sibling for 8pm; full normal pool starts as before';
END $t$;
ROLLBACK;
