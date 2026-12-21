-- _results_06 TEST: runs the migration and checks it inside one transaction that always fails with
-- DRYRUN_OK (or a real error), so nothing is kept. Read-only in effect.
BEGIN;


CREATE OR REPLACE FUNCTION public.claim_user_streaks(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result                 JSONB := '{"status": null, "daily_streaks_details": null, "error": null, "called": "3118"}';
    streaks_details        JSONB;
    today_date             DATE        := CURRENT_DATE;
    yesterday_date         DATE        := CURRENT_DATE - INTERVAL '1 day';
    last_streak_date       DATE;
    last_streak_count      INT;
    streak_reached         BOOLEAN;
    current_streak_count   INT         := 1;
    existing_today_record  BOOLEAN     := FALSE;
    reward_data            JSONB;
    expire_time            TIMESTAMPTZ;

    -- Role-driven streak config
    v_paid_amount          NUMERIC;
    v_max_duration         INT;
    v_reward_expires_hour  INT;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;


    -- ── Fetch role-driven streak config for this user ────────────────────────
    SELECT
        rt.roles_streak_amount,
        rt.roles_streak_duration,
        rt.roles_streak_expires
    INTO
        v_paid_amount,
        v_max_duration,
        v_reward_expires_hour
    FROM   public.users_table  ut
    JOIN   public.roles_table  rt ON rt.roles_id = ut.roles_id
    WHERE  ut.users_id = p_user_id;

    -- Fallback if user/role not found
    IF v_max_duration IS NULL THEN
        v_paid_amount         := 0;
        v_max_duration        := 30;
        v_reward_expires_hour := 24;
    END IF;

    -- ── Check if today's record already exists ───────────────────────────────
    SELECT EXISTS(
        SELECT 1 FROM public.daily_streaks_table
        WHERE  users_id    = p_user_id
          AND  streak_date = today_date
    ) INTO existing_today_record;

    -- ── Get most recent streak before today ──────────────────────────────────
    SELECT streak_date, daily_streaks_count
    INTO   last_streak_date, last_streak_count
    FROM   public.daily_streaks_table
    WHERE  users_id    = p_user_id
      AND  streak_date < today_date
      AND  streak_date >= CURRENT_DATE - v_max_duration * INTERVAL '1 day'
    ORDER  BY streak_date DESC
    LIMIT  1;

    IF NOT existing_today_record THEN

        -- ── Calculate streak count ───────────────────────────────────────────
        IF last_streak_date IS NOT NULL THEN
            IF last_streak_date = yesterday_date THEN
                SELECT daily_streaks_reached INTO streak_reached
                FROM   public.daily_streaks_table
                WHERE  users_id    = p_user_id
                  AND  streak_date = yesterday_date;

                -- If yesterday already hit max, reset to 1
                current_streak_count := CASE WHEN streak_reached THEN 1
                                             ELSE last_streak_count + 1 END;
            ELSE
                -- Missed a day — reset
                current_streak_count := 1;
            END IF;
        ELSE
            current_streak_count := 1;
        END IF;

        -- ── Insert today's record ────────────────────────────────────────────
        INSERT INTO public.daily_streaks_table (
            users_id,
            daily_streaks_count,
            daily_streaks_reached,
            streak_date,
            daily_streaks_created_at,
            daily_streaks_awarded
        ) VALUES (
            p_user_id,
            current_streak_count,
            current_streak_count = v_max_duration,
            today_date,
            now()::TEXT,
            CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END
        )
        RETURNING jsonb_build_object(
            'daily_streaks_count',       current_streak_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  now(),
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     current_streak_count = v_max_duration,
            'daily_streaks_awarded',     CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END,
            'redeem_code_details', jsonb_build_object(
                'redeem_code_id',      NULL,
                'redeem_code_value',   NULL,
                'redeem_code_expires', NULL
            )
        ) INTO streaks_details;

        -- ── Issue redeem code if max streak reached ──────────────────────────
        IF current_streak_count = v_max_duration AND v_paid_amount > 0 THEN
            expire_time := NOW() + v_reward_expires_hour * INTERVAL '1 hour';

            SELECT create_reward_redeem_code(
                p_user_id,
                v_paid_amount,
                'STREAK',
                expire_time,
                'STREAK'
            ) INTO reward_data;

            IF (reward_data->>'redeem_code_id')::UUID IS NOT NULL THEN
                UPDATE public.daily_streaks_table
                SET    daily_streaks_rewarded = TRUE,
                       redeem_code_id         = (reward_data->>'redeem_code_id')::UUID
                WHERE  users_id    = p_user_id
                  AND  streak_date = today_date;

                streaks_details := jsonb_set(streaks_details, '{redeem_code_details}', reward_data::JSONB);
            END IF;
        END IF;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.success"', false);

    ELSE
        -- ── Return existing today record ─────────────────────────────────────
        SELECT jsonb_build_object(
            'daily_streaks_count',       daily_streaks_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  daily_streaks_created_at,
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     daily_streaks_reached,
            'daily_streaks_awarded',     daily_streaks_awarded,
            'redeem_code_details', COALESCE(
                (
                    SELECT jsonb_build_object(
                        'redeem_code_id',      rct.redeem_code_id,
                        'redeem_code_value',   rct.redeem_code_value,
                        'redeem_code_expires', rct.redeem_code_expires
                    )
                    FROM redeem_code_table rct
                    WHERE rct.redeem_code_id = dst.redeem_code_id
                ),
                jsonb_build_object(
                    'redeem_code_id',      NULL,
                    'redeem_code_value',   NULL,
                    'redeem_code_expires', NULL
                )
            )
        ) INTO streaks_details
        FROM public.daily_streaks_table dst
        WHERE users_id    = p_user_id
          AND streak_date = today_date;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.existing"', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"StreaksReward.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.claim_user_mission(p_locale text, p_mission_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_country text;
  p_gender text;
  p_age text;
    p_user_id uuid;
    result JSONB := '{"status": null, "reward_claim_details": null, "mission_count_details": null, "error": null,"called": "918"}';
    reward_id UUID;
    progress_rewarded BOOLEAN;
    progress_completed BOOLEAN;
    progress_id UUID;
    reward_data JSONB;
    count_details JSONB;
    mission_exists BOOLEAN;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;




  -- [gate] one server-authoritative derivation (identity + demographics) via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    -- Validate required parameters
    IF p_user_id IS NULL OR p_mission_id IS NULL THEN
        result := jsonb_set(result, '{status}', '"MissionReward.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- Check if mission exists
    SELECT EXISTS(SELECT 1 FROM mission_table WHERE mission_id = p_mission_id) INTO mission_exists;
    IF NOT mission_exists THEN
        result := jsonb_set(result, '{status}', '"MissionReward.mission_not_found"', false);
        RETURN result;
    END IF;

    -- Check if user already has progress for this mission
    SELECT mt.reward_id, mpt.mission_progress_id ,COALESCE(mpt.mission_progress_rewarded,FALSE), COALESCE(mpt.mission_progress_completed, FALSE) INTO reward_id, progress_id, progress_rewarded, progress_completed
    FROM mission_table mt
    LEFT JOIN mission_progress_table mpt ON 
        mpt.mission_id = mt.mission_id AND 
        mpt.users_id = p_user_id
    WHERE mt.mission_id = p_mission_id;

    IF progress_rewarded = TRUE THEN
        SELECT * INTO count_details FROM public.get_user_missions_count(p_locale);

        IF (count_details->>'mission_data')::JSONB IS NOT NULL THEN
            result := jsonb_set(result, '{mission_count_details}', (count_details->>'mission_data')::JSONB, false);
        END IF;
        
        result := jsonb_set(result, '{status}', '"MissionReward.duplicate"', false);
        RETURN result;
    END IF;
    
    -- If no progress exists and mission is valid, claim reward
    IF reward_id IS NULL OR progress_completed = FALSE THEN
        result := jsonb_set(result, '{status}', '"MissionReward.no_reward"', false);
        RETURN result;
    END IF;

    SELECT * INTO reward_data FROM reward_user(
        p_user_id, p_locale, p_country, p_gender, p_age,'MISSION', reward_id, 'MISSION'
    );

    -- Process reward result
    IF (reward_data->>'status')::TEXT = 'RewardStatus.success' AND (reward_data->'redeem_code'->>'redeem_code_id')::UUID IS NOT NULL THEN 

        UPDATE mission_progress_table 
        SET mission_progress_rewarded = TRUE, 
        mission_progress_updated_at = NOW(),
        redeem_code_id = (reward_data->'redeem_code'->>'redeem_code_id')::UUID
        WHERE mission_progress_id = progress_id;

        result := jsonb_set(result, '{reward_claim_details}', jsonb_build_object(
            'reward_claim_redeem_code', (reward_data->>'redeem_code')::JSONB,
            'reward_claim_amount', (reward_data->>'value')::NUMERIC
        ));

        SELECT * INTO count_details FROM public.get_user_missions_count(p_locale);

        IF (count_details->>'mission_data')::JSONB IS NOT NULL THEN
            result := jsonb_set(result, '{mission_count_details}', (count_details->>'mission_data')::JSONB, false);
        END IF;

        result := jsonb_set(result, '{status}', '"MissionReward.success"', false);
    ELSE 
        result := jsonb_set(result, '{status}', '"MissionReward.failed"', false);
        result := jsonb_set(result, '{error}', reward_data->'error', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"MissionReward.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.claim_user_achievements(p_locale text, p_achievements_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_country text;
  p_gender text;
  p_age text;
    p_user_id uuid;
    result JSONB := '{"status": null, "reward_claim_details": null, "achievements_count_details": null, "error": null,"called": "1118"}';
    reward_id UUID;
    progress_rewarded BOOLEAN;
    progress_completed BOOLEAN;
    progress_id UUID;
    reward_data JSONB;
    count_details JSONB;
    achievements_exists BOOLEAN;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;




  -- [gate] one server-authoritative derivation (identity + demographics) via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    -- Validate required parameters
    IF p_user_id IS NULL OR p_achievements_id IS NULL THEN
        result := jsonb_set(result, '{status}', '"AchievementReward.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- Check if mission exists
    SELECT EXISTS(SELECT 1 FROM achievements_table WHERE achievements_id = p_achievements_id) INTO achievements_exists;
    IF NOT achievements_exists THEN
        result := jsonb_set(result, '{status}', '"AchievementReward.achievement_not_found"', false);
        RETURN result;
    END IF;

    -- Check if user already has progress for this achievements
    SELECT at.reward_id, apt.achievements_progress_id ,COALESCE(apt.achievements_progress_rewarded,FALSE),COALESCE(apt.achievements_progress_completed,FALSE) INTO reward_id, progress_id, progress_rewarded, progress_completed
    FROM achievements_table at
    LEFT JOIN achievements_progress_table apt ON 
        apt.achievements_id = at.achievements_id AND 
        apt.users_id = p_user_id
    WHERE at.achievements_id = p_achievements_id;

    IF progress_rewarded = TRUE THEN
        SELECT * INTO count_details FROM public.get_user_achievements_count(p_locale);

        IF (count_details->>'achievements_data')::JSONB IS NOT NULL THEN
            result := jsonb_set(result, '{achievements_count_details}', (count_details->>'achievements_data')::JSONB, false);
        END IF;
        
        result := jsonb_set(result, '{status}', '"AchievementReward.duplicate"', false);
        RETURN result;
    END IF;
    
    -- If no progress exists and achievements is valid, claim reward
    IF reward_id IS NULL OR progress_completed = FALSE THEN
        result := jsonb_set(result, '{status}', '"AchievementReward.no_reward"', false);
        RETURN result;
    END IF;

    SELECT * INTO reward_data FROM reward_user(
        p_user_id, p_locale, p_country, p_gender, p_age,'ACHIEVE', reward_id,
        'ACHIEVEMENT'
    );

    -- Process reward result
    IF (reward_data->>'status')::TEXT = 'RewardStatus.success' AND (reward_data->'redeem_code'->>'redeem_code_id')::UUID IS NOT NULL  THEN 

        UPDATE achievements_progress_table 
        SET achievements_progress_rewarded = TRUE, 
        achievements_progress_updated_at = NOW(),
        redeem_code_id = (reward_data->'redeem_code'->>'redeem_code_id')::UUID
        WHERE achievements_progress_id = progress_id;

        result := jsonb_set(result, '{reward_claim_details}', jsonb_build_object(
            'reward_claim_redeem_code', (reward_data->>'redeem_code')::JSONB,
            'reward_claim_amount', (reward_data->>'value')::NUMERIC
        ));

        SELECT * INTO count_details FROM public.get_user_achievements_count(p_locale);

        IF (count_details->>'achievements_data')::JSONB IS NOT NULL THEN
            result := jsonb_set(result, '{achievements_count_details}', (count_details->>'achievements_data')::JSONB, false);
        END IF;

        result := jsonb_set(result, '{status}', '"AchievementReward.success"', false);
    ELSE 
        result := jsonb_set(result, '{status}', '"AchievementReward.failed"', false);
        result := jsonb_set(result, '{error}', reward_data->'error', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"AchievementReward.error"', false);
        RETURN result;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.create_reward_redeem_code(uuid,numeric,text,timestamptz,text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.create_reward_redeem_code(uuid,numeric,text,timestamptz,text) TO service_role;
REVOKE EXECUTE ON FUNCTION public.create_user_redeem_code(uuid,integer,uuid) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.create_user_redeem_code(uuid,integer,uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.reward_user(uuid,text,text,text,text,text,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.reward_user(uuid,text,text,text,text,text,uuid,text) TO service_role;

-- charge_user_quiz_pool already forces auth.uid() for clients; it only needs to reach
-- create_user_redeem_code (the change code when a redeem code is worth more than the entry).
ALTER FUNCTION public.charge_user_quiz_pool(uuid,uuid,text,text,text,text,text) SECURITY DEFINER;

-- Claims are for signed-in users, never the anon key.
REVOKE EXECUTE ON FUNCTION public.claim_user_streaks(text), public.claim_user_mission(text,uuid), public.claim_user_achievements(text,uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.claim_user_streaks(text), public.claim_user_mission(text,uuid), public.claim_user_achievements(text,uuid) TO authenticated, service_role;


-- A real, non-guest user whose role pays a streak reward; set up 29 days so today's tap reaches the max.
CREATE TEMP TABLE t06 ON COMMIT DROP AS
  SELECT ut.users_id AS uid, rt.roles_streak_duration AS dur, rt.roles_streak_amount AS amt
  FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE rt.roles_streak_amount > 0 AND rt.roles_streak_duration BETWEEN 2 AND 60
  ORDER BY ut.users_created_at LIMIT 1;
DELETE FROM daily_streaks_table WHERE users_id = (SELECT uid FROM t06)
  AND streak_date >= CURRENT_DATE - ((SELECT dur FROM t06) + 1) * INTERVAL '1 day';
INSERT INTO daily_streaks_table (users_id, daily_streaks_count, daily_streaks_reached, streak_date, daily_streaks_created_at, daily_streaks_awarded)
  SELECT uid, g, false, CURRENT_DATE - (dur - g) * INTERVAL '1 day', now()::text, 0
  FROM t06, generate_series(1, (SELECT dur FROM t06) - 1) g;
GRANT SELECT ON t06 TO authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true) FROM t06;
SET LOCAL ROLE authenticated;
DO $t$
DECLARE r jsonb; m jsonb; blocked int := 0;
BEGIN
  r := public.claim_user_streaks('en');
  IF r->>'status' <> 'StreaksReward.success' THEN RAISE EXCEPTION 'streak claim failed: %', r; END IF;
  IF r->'daily_streaks_details'->'redeem_code_details'->>'redeem_code_id' IS NULL THEN
    RAISE EXCEPTION 'streak reached the max but no reward code: %', r; END IF;
  BEGIN PERFORM public.create_reward_redeem_code(NULL, 99999, 'HACK', NULL, NULL); EXCEPTION WHEN insufficient_privilege THEN blocked := blocked + 1; END;
  BEGIN PERFORM public.create_user_redeem_code(NULL, 99999, NULL); EXCEPTION WHEN insufficient_privilege THEN blocked := blocked + 1; END;
  BEGIN PERFORM public.reward_user(NULL, 'en', NULL, NULL, NULL, 'X', gen_random_uuid(), 'X'); EXCEPTION WHEN insufficient_privilege THEN blocked := blocked + 1; END;
  IF blocked <> 3 THEN RAISE EXCEPTION 'only % of 3 internal functions blocked', blocked; END IF;
  m := public.claim_user_mission('en', gen_random_uuid());
  RAISE EXCEPTION 'DRYRUN_OK streak=% code=% blocked=% mission_unknown=%',
    r->'daily_streaks_details'->>'daily_streaks_count', r->'daily_streaks_details'->'redeem_code_details'->>'redeem_code_value' IS NOT NULL,
    blocked, m->>'status';
END $t$;
ROLLBACK;
