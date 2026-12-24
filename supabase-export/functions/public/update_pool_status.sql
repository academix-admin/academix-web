-- schema:   public
-- function: update_pool_status(p_pools_id uuid, p_previous_task text, p_public boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
            -- _games_01b: a pool opened before the start for the day's topic and challenge joins that game (sealing
            -- lets many pools of it run together); it inherits the start time and is linked to the day's game.
            IF schedule_time IS NULL THEN
                SELECT sg.starts_at, sg.game_date INTO schedule_time, game_day FROM scheduled_game_table sg
                 WHERE sg.topics_id = (pool_record->>'topics_id')::UUID AND sg.challenge_id = (pool_record->>'challenge_id')::UUID
                   AND sg.starts_at > NOW() + INTERVAL '5 seconds'
                 ORDER BY sg.starts_at LIMIT 1;
                IF schedule_time IS NOT NULL THEN
                    UPDATE pools_table SET pools_starting_at = schedule_time WHERE pools_id = p_pools_id;
                    INSERT INTO scheduled_game_pool_table (game_date, pools_id) VALUES (game_day, p_pools_id) ON CONFLICT DO NOTHING;
                END IF;
            END IF;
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
