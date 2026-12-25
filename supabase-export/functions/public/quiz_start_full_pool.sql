-- schema:   public
-- function: quiz_start_full_pool()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

