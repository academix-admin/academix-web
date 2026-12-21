-- _results_02 TEST (dry run): creates everything inside a transaction, checks it, then raises
-- DRYRUN_OK so nothing is kept.
BEGIN;

CREATE OR REPLACE FUNCTION public.apply_mission_progress(p_user_id uuid, p_progress_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_02: the mission progress logic, for the pool pipeline (gamify_pool_quiz) to call in
-- its own transaction instead of a fire-and-forget async_rpc that could be lost. Not callable
-- by clients (EXECUTE revoked); the public update_user_mission_progress keeps its caller check and calls this.
DECLARE
  v_mission RECORD;
  v_progress_id UUID;
  v_current_progress INT;
  v_required_count INT;
  v_requirement JSONB;
  v_is_completed BOOLEAN;
  v_updated_count INT := 0;
  v_mission_types TEXT[];
  v_result JSONB := '{"status": "success", "updated_missions": []}';
BEGIN
  -- Validate input data
  IF p_user_id IS NULL OR p_progress_data IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'Invalid input parameters');
  END IF;

  -- Extract mission types safely
  SELECT ARRAY(
    SELECT jsonb_array_elements_text(p_progress_data->'types')
  ) INTO v_mission_types;
  
  -- Process relevant missions in a single query
  FOR v_mission IN
    SELECT 
      mt.mission_id,
      mt.mission_type,
      (mt.mission_requirement)::JSONB as v_requirement,
      mpt.mission_progress_id,
      COALESCE((mpt.mission_progress_value->>'count')::INT, 0) as current_progress,
      COALESCE(mpt.mission_progress_completed, FALSE) as is_completed
    FROM mission_table mt
    LEFT JOIN mission_progress_table mpt 
      ON mpt.users_id = p_user_id 
      AND mpt.mission_id = mt.mission_id
    WHERE mt.mission_is_active = TRUE
      AND jsonb_typeof(mt.mission_requirement) = 'object'
      AND (mt.mission_requirement->>'count')::INT > 0
      AND mt.mission_type = ANY(v_mission_types)
      AND (mpt.mission_progress_id IS NULL OR NOT mpt.mission_progress_completed)
  LOOP

    -- Skip if already completed
    CONTINUE WHEN v_mission.is_completed;
    
    v_requirement := v_mission.v_requirement;

    -- Skip if requirements not met for quiz_category
    IF v_mission.mission_type = 'MissionType.quiz_category' THEN
      IF (v_requirement->>'category_id') IS NULL OR (p_progress_data->>'category_id') IS NULL THEN
        CONTINUE;
      ELSIF (v_requirement->>'category_id')::UUID <> (p_progress_data->>'category_id')::UUID THEN
        CONTINUE;
      END IF;
      -- More mission-specific validations can be added here
    END IF;

    -- Calculate new progress
    v_required_count := (v_requirement->>'count')::INT;
    v_current_progress := v_mission.current_progress + 1;
    v_is_completed := v_current_progress >= v_required_count;
    
    -- Insert or update progress
    IF v_mission.mission_progress_id IS NULL THEN
      INSERT INTO mission_progress_table(
        users_id, mission_id, mission_progress_value,
        mission_progress_completed
      )
      VALUES (
        p_user_id, v_mission.mission_id, jsonb_build_object('count', v_current_progress),
        v_is_completed
      )
      RETURNING mission_progress_id INTO v_progress_id;
    ELSE
      UPDATE mission_progress_table
      SET 
        mission_progress_value = jsonb_build_object('count', v_current_progress),
        mission_progress_completed = v_is_completed,
        mission_progress_updated_at = NOW()
      WHERE mission_progress_id = v_mission.mission_progress_id;
    END IF;

    -- Record updated mission
    v_result := jsonb_set(
      v_result,
      '{updated_missions}',
      (v_result->'updated_missions') || jsonb_build_object(
        'mission_id', v_mission.mission_id,
        'new_progress', v_current_progress,
        'completed', v_is_completed
      )
    );

    v_updated_count := v_updated_count + 1;
  END LOOP;

  -- Add total count
  v_result := jsonb_set(v_result, '{count}', to_jsonb(v_updated_count));
  
  RETURN v_result;
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object(
      'status', 'error',
      'message', SQLERRM,
      'count', v_updated_count,
      'updated_missions', v_result->'updated_missions'
    );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.apply_mission_progress(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_mission_progress(uuid, jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.apply_achievements_progress(p_user_id uuid, p_progress_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_02: the achievements progress logic, for the pool pipeline (gamify_pool_quiz) to call in
-- its own transaction instead of a fire-and-forget async_rpc that could be lost. Not callable
-- by clients (EXECUTE revoked); the public update_user_achievements_progress keeps its caller check and calls this.
DECLARE
  v_achievement RECORD;
  v_progress_id UUID;
  v_current_progress INT;
  v_required_count INT;
  v_requirement JSONB;
  v_is_completed BOOLEAN;
  v_updated_count INT := 0;
  v_achievements_types TEXT[];
  v_result JSONB := '{"status": "success", "updated_achievements": []}';
BEGIN
  -- Validate input data
  IF p_user_id IS NULL OR p_progress_data IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'Invalid input parameters');
  END IF;

  -- Extract achievements types safely
  SELECT ARRAY(
    SELECT jsonb_array_elements_text(p_progress_data->'types')
  ) INTO v_achievements_types;
  
  -- Process relevant achievements in a single query
  FOR v_achievement IN
    SELECT 
      at.achievements_id,
      at.achievements_type,
      (at.achievements_requirement)::JSONB as v_requirement,
      apt.achievements_progress_id,
      COALESCE((apt.achievements_progress_value->>'count')::INT, 0) as current_progress,
      COALESCE(apt.achievements_progress_completed, FALSE) as is_completed
    FROM achievements_table at
    LEFT JOIN achievements_progress_table apt 
      ON apt.users_id = p_user_id 
      AND apt.achievements_id = at.achievements_id
    WHERE at.achievements_is_active = TRUE
      AND jsonb_typeof(at.achievements_requirement) = 'object'
      AND (at.achievements_requirement->>'count')::INT > 0
      AND at.achievements_type = ANY(v_achievements_types)
      AND (apt.achievements_progress_id IS NULL OR NOT apt.achievements_progress_completed)
  LOOP

    -- Skip if already completed
    CONTINUE WHEN v_achievement.is_completed;
    
    v_requirement := v_achievement.v_requirement;

    -- Skip if requirements not met for top_category
    IF v_achievement.achievements_type = 'AchievementType.first_top' THEN
      IF (v_requirement->>'rank_category') IS NULL OR (p_progress_data->>'rank_category') IS NULL THEN
        CONTINUE;
      ELSIF (v_requirement->>'rank_category')::TEXT <> (p_progress_data->>'rank_category')::TEXT THEN
        CONTINUE;
      END IF;
      -- More achievement-specific validations can be added here
    END IF;

    -- Calculate new progress
    v_required_count := (v_requirement->>'count')::INT;
    v_current_progress := v_achievement.current_progress + 1;
    v_is_completed := v_current_progress >= v_required_count;
    
    -- Insert or update progress
    IF v_achievement.achievements_progress_id IS NULL THEN
      INSERT INTO achievements_progress_table(
        users_id, achievements_id, achievements_progress_value,
        achievements_progress_completed
      )
      VALUES (
        p_user_id, v_achievement.achievements_id, jsonb_build_object('count', v_current_progress),
        v_is_completed
      )
      RETURNING achievements_progress_id INTO v_progress_id;
    ELSE
      UPDATE achievements_progress_table
      SET 
        achievements_progress_value = jsonb_build_object('count', v_current_progress),
        achievements_progress_completed = v_is_completed,
        achievements_progress_updated_at = NOW()
      WHERE achievements_progress_id = v_achievement.achievements_progress_id;
    END IF;

    -- Record updated achievements
    v_result := jsonb_set(
      v_result,
      '{updated_achievements}',
      (v_result->'updated_achievements') || jsonb_build_object(
        'achievements_id', v_achievement.achievements_id,
        'new_progress', v_current_progress,
        'completed', v_is_completed
      )
    );

    v_updated_count := v_updated_count + 1;
  END LOOP;

  -- Add total count
  v_result := jsonb_set(v_result, '{count}', to_jsonb(v_updated_count));
  
  RETURN v_result;
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object(
      'status', 'error',
      'message', SQLERRM,
      'count', v_updated_count,
      'updated_achievements', v_result->'updated_achievements'
    );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.apply_achievements_progress(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_achievements_progress(uuid, jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.update_user_mission_progress(p_user_id uuid, p_progress_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_02: the caller check, then the logic in apply_mission_progress (unchanged).
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN public.apply_mission_progress(p_user_id, p_progress_data);
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_user_achievements_progress(p_user_id uuid, p_progress_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_02: the caller check, then the logic in apply_achievements_progress (unchanged).
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN public.apply_achievements_progress(p_user_id, p_progress_data);
END;
$function$;

-- _results_02: no client calls these (they let a signed-in user raise their own mission and
-- achievement progress); the pool pipeline uses the apply_* functions.
REVOKE EXECUTE ON FUNCTION public.update_user_mission_progress(uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_user_achievements_progress(uuid, jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reward_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  pool_data           RECORD;
  members_size        INT;
  quiz_price          NUMERIC;
  top_price           NUMERIC;
  mid_price           NUMERIC;
  bot_price           NUMERIC;
  dev_charge_rate     NUMERIC;
  quiz_points         INT;
  mode_checker        TEXT;
  min_size            INT;

  dev_charge_list     JSONB := '{"6": 2.38, "7": 4.76, "8": 9.52, "9": 14.28}';

  dev_charge          NUMERIC;
  total_pool          NUMERIC;
  remaining_after_dev NUMERIC;
  total_paid          NUMERIC;
  remaining_for_rank  NUMERIC;
  rank_weight_total   NUMERIC;

  winners_size        INT;
  each_category       INT;
  top_start           INT;
  top_end             INT;
  mid_start           INT;
  mid_end             INT;
  bot_start           INT;
  bot_end             INT;
BEGIN

  -- ── [1] Lock pool row ─────────────────────────────────────────────────────
  SELECT * INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN; END IF;

  -- ── [2] Guard: must be ranked and not yet rewarded ────────────────────────
  IF pool_data.pools_ranked_at IS NULL OR pool_data.pools_rewarded_at IS NOT NULL THEN
    RETURN;
  END IF;

  -- ── [3] Load challenge parameters ─────────────────────────────────────────
  SELECT
    ct.challenge_min_participants,
    ct.challenge_price,
    ct.challenge_top_share,
    ct.challenge_mid_share,
    ct.challenge_bot_share,
    ct.challenge_development_charge,
    ct.challenge_points,
    gmt.game_mode_checker
  INTO
    min_size, quiz_price, top_price, mid_price, bot_price,
    dev_charge_rate, quiz_points, mode_checker
  FROM challenge_table ct
  LEFT JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
  WHERE ct.challenge_id = pool_data.challenge_id;

  -- ── [4] Count members ─────────────────────────────────────────────────────
  SELECT COUNT(*) INTO members_size
  FROM pools_members_table
  WHERE pools_id = p_pool_id;

  IF members_size = 0 THEN RETURN; END IF;

  -- ── [5] Multiplayer ───────────────────────────────────────────────────────
  IF mode_checker <> 'GameMode.1v1' THEN

    -- ── [5a] Pool financials ─────────────────────────────────────────────────
    --
    --    dev_charge is ring-fenced for the platform and pay_pool_quiz.
    --    Players only ever receive from remaining_after_dev.
    --    Tiered dev charge for 6–9, flat rate for 10+.
    total_pool := members_size * quiz_price;

    dev_charge := total_pool * (
      COALESCE(
        (dev_charge_list->>(members_size::TEXT))::NUMERIC,
        dev_charge_rate
      ) / 100
    );

    remaining_after_dev := total_pool - dev_charge;

    -- ── [5b] Winner category boundaries ──────────────────────────────────────
    --
    --    winners_size scales with pool: at least 3, at most members_size.
    --    Each category gets ~1/3. Remainder adjustment ensures exact sum.
    winners_size := GREATEST(3, LEAST(
      CEIL((3.0 * members_size) / GREATEST(min_size, 10))::INT,
      members_size
    ));

    each_category := CEIL(winners_size / 3.0)::INT;

    top_end := each_category;
    mid_end := each_category * 2;
    bot_end := winners_size;

    CASE winners_size % 3
      WHEN 1 THEN top_end := top_end - 1; mid_end := mid_end - 1;
      WHEN 2 THEN top_end := top_end - 1;
      ELSE NULL;
    END CASE;

    top_start := 1;
    mid_start := top_end + 1;
    bot_start := mid_end + 1;

    -- ── [5c] Assign winner prizes and points ──────────────────────────────────
    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN 'Position.top'
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN 'Position.mid'
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN 'Position.bot'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN top_price
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN mid_price
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN bot_price
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank BETWEEN top_start AND bot_end;

    -- ── [5d] Remaining after winner prizes ────────────────────────────────────
    SELECT COALESCE(SUM(pools_members_price), 0) INTO total_paid
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank BETWEEN top_start AND bot_end;

    remaining_for_rank := GREATEST(remaining_after_dev - total_paid, 0);

    -- ── [5e] Rank weight total ────────────────────────────────────────────────
    --
    --    Weight = members_size − rank + 1.
    --    Higher-ranked members receive a proportionally larger share.
    SELECT COALESCE(SUM(members_size - pools_members_rank + 1), 0)
    INTO rank_weight_total
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank > bot_end;

    -- ── [5f] Assign rank prizes and points ────────────────────────────────────
    --
    --    Each rank member's prize = their weight / total_weight × remaining_for_rank.
    --    Σ(weight/total_weight) = 1 so total rank prizes = remaining_for_rank exactly.
    UPDATE pools_members_table pmt
    SET
      pools_members_category = 'Position.rank',
      pools_members_price    = CASE
        WHEN rank_weight_total > 0
        THEN GREATEST(0,
          (remaining_for_rank * (members_size - pmt.pools_members_rank + 1))
          / rank_weight_total
        )
        ELSE 0
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - pmt.pools_members_rank + 1)::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank > bot_end;

  -- ── [6] 1v1 ───────────────────────────────────────────────────────────────
  --
  --    The remainder after top + mid IS the dev_charge — goes entirely to
  --    platform / pay_pool_quiz contributors. Players receive exactly
  --    top_price (winner) and mid_price (loser). No rank members in 1v1.
  ELSE

    total_pool := quiz_price * 2;
    dev_charge := total_pool - (top_price + mid_price);

    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank = 1 THEN 'Position.top'
        ELSE                                 'Position.mid'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank = 1 THEN top_price
        ELSE                                 mid_price
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id;

  END IF;

  -- ── [7] Mark pool as rewarded + record pool financials ────────────────────
  --
  --    pools_total_amount and pools_dev_charge are set here because
  --    reward_pool_quiz is the only function that computes these values.
  --    complete_pool_quiz and pay_pool_quiz read them later to compute
  --    pools_platform_kept.
  UPDATE pools_table
  SET
    pools_rewarded_at  = clock_timestamp(),
    pools_total_amount = total_pool,
    pools_dev_charge   = dev_charge
  WHERE pools_id = p_pool_id;

END;
$function$;

CREATE OR REPLACE FUNCTION public.gamify_pool_quiz(p_pool_id uuid, jwt_token text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  member UUID;
  member_id UUID;
  member_rank INT;
  member_category TEXT;
  pool_data RECORD;
BEGIN

    SELECT * INTO pool_data FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    
    IF NOT FOUND OR pool_data.pools_paid_at IS NULL OR pool_data.pools_gamified_at IS NOT NULL THEN 
      RETURN;
    END IF;
     
    -- Get all members 
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'member_id',pmt.pools_members_id,
        'rank', pmt.pools_members_rank,
        'category',pmt.pools_members_category
      )                    
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = p_pool_id;

    -- _results_02: a pool with no members is just marked (array_length of an empty array is NULL).
    FOR i IN 1..COALESCE(array_length(results, 1), 0) LOOP
      result := results[i];
      member_id := (result->>'member_id')::UUID;
      member := (result->>'users_id')::UUID;
      member_rank := (result->>'rank')::INT;  
      member_category := (result->>'category')::TEXT;


      -- _results_02: missions and achievements in this transaction (they were fire-and-forget
      -- async_rpc calls, and the pool was marked gamified whether or not they landed). Progress is
      -- no longer sent: get_user_engagement reads the quiz records (_results_01).
      PERFORM public.apply_mission_progress(
            member,
            jsonb_build_object('types', to_jsonb(array['MissionType.first_quiz']))
      );
      PERFORM public.apply_achievements_progress(
            member,
            jsonb_build_object(
              'types', to_jsonb(array['AchievementType.first_top']),
              'rank_category', member_category
            )
      );

    END LOOP;

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$;

DO $test$
DECLARE
  r jsonb;
  pool uuid;
  noshow_points numeric;
BEGIN
  -- The internal functions answer like the public ones did.
  r := public.apply_mission_progress(gen_random_uuid(), '{"types": ["MissionType.none"]}'::jsonb);
  IF r->>'status' IS NULL THEN RAISE EXCEPTION 'apply_mission_progress answered %', r; END IF;
  r := public.apply_achievements_progress(gen_random_uuid(), '{"types": ["AchievementType.none"]}'::jsonb);
  IF r->>'status' IS NULL THEN RAISE EXCEPTION 'apply_achievements_progress answered %', r; END IF;

  -- Clients cannot call them.
  IF has_function_privilege('authenticated', 'public.apply_mission_progress(uuid, jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated can call apply_mission_progress';
  END IF;
  IF has_function_privilege('anon', 'public.apply_achievements_progress(uuid, jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon can call apply_achievements_progress';
  END IF;
  IF has_function_privilege('authenticated', 'public.update_user_mission_progress(uuid, jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated can still raise its own mission progress';
  END IF;

  -- Re-reward a finished pool that had a no-show, inside this transaction, and check the points.
  SELECT m.pools_id INTO pool
  FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
  WHERE p.pools_rewarded_at IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM question_tracker_table q JOIN pools_question_table pq ON pq.pools_question_id = q.pools_question_id
                    WHERE pq.pools_id = m.pools_id AND q.users_id = m.users_id)
  LIMIT 1;
  IF pool IS NOT NULL THEN
    UPDATE pools_table SET pools_rewarded_at = NULL WHERE pools_id = pool;
    PERFORM public.reward_pool_quiz(pool);
    SELECT max(m.pools_members_points) INTO noshow_points
    FROM pools_members_table m
    WHERE m.pools_id = pool
      AND NOT EXISTS (SELECT 1 FROM question_tracker_table q JOIN pools_question_table pq ON pq.pools_question_id = q.pools_question_id
                      WHERE pq.pools_id = pool AND q.users_id = m.users_id);
    IF noshow_points <> 0 THEN RAISE EXCEPTION 'a no-show still got % points', noshow_points; END IF;
  END IF;

  RAISE EXCEPTION 'DRYRUN_OK (no-show pool tested: %)', pool IS NOT NULL;
END
$test$;

ROLLBACK;
