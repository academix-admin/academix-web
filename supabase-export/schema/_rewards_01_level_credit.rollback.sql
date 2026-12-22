-- Codes already issued stay valid (play credit someone holds is never taken back).
BEGIN;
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

    -- _invite_01: the inviters' share of this pool's charge and the first-paid-quiz credits, in this
    -- transaction (idempotent per pool and friend).
    PERFORM public.apply_invite_progress(p_pool_id);

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_engagement(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_01: computed from the quiz records (pools_members_table for finished pools), the same
-- source as the quiz history, instead of user_engagement_progress_table, which an accumulator fed
-- by fire-and-forget async_rpc calls kept behind (lost updates). Only the caller's rows (auth.uid()).
-- Keys and meanings unchanged:
--   progress_points -> the level (sum of pools_members_points)
--   progress_questions / total_questions -> correct answers / questions in those pools
--   progress_time / total_time -> time spent answering / time allowed
--   progress_quiz_count -> quizzes finished; progress_win_count -> finished in Top (Position.top)
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "error": null, "user_engagement_details": null, "called": "10200"}';
    v RECORD;
BEGIN
    SELECT
      COALESCE(SUM(pmt.pools_members_points), 0)                    AS points,
      COALESCE(SUM(pmt.pools_completed_question_tracker_size), 0)   AS correct,
      COALESCE(SUM(q.question_count), 0)                            AS questions,
      COALESCE(SUM(pmt.pools_completed_question_tracker_time), 0)   AS time_used,
      COALESCE(SUM(pt.pools_duration), 0)                           AS time_allowed,
      COUNT(pmt.pools_members_id)                                   AS quizzes,
      COUNT(pmt.pools_members_id) FILTER (WHERE pmt.pools_members_category = 'Position.top') AS top
    INTO v
    FROM pools_members_table pmt
    JOIN pools_table pt ON pt.pools_id = pmt.pools_id
    LEFT JOIN LATERAL (
      SELECT COUNT(*) AS question_count FROM pools_question_table pqt WHERE pqt.pools_id = pmt.pools_id
    ) q ON TRUE
    WHERE p_user_id IS NOT NULL
      AND pmt.users_id = p_user_id
      AND pt.pools_completed_at IS NOT NULL;

    result := jsonb_set(result, '{user_engagement_details}', jsonb_build_object(
      'user_engagement_progress_points_details', get_engagement_level_info_by_points(v.points, p_locale),
      'user_engagement_progress_questions',      v.correct,
      'user_engagement_progress_quiz_count',     v.quizzes,
      'user_engagement_progress_time',           v.time_used,
      'user_engagement_total_time',              v.time_allowed,
      'user_engagement_total_questions',         v.questions,
      'user_engagement_progress_win_count',      v.top
    ), false);
    result := jsonb_set(result, '{status}', '"EngagementStatus.success"', false);
    RETURN result;
EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"EngagementStatus.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_streaks(p_locale text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid := auth.uid();
    v_sun_date DATE;
    v_today DATE := CURRENT_DATE;
    v_max_streak INT := 30;
BEGIN
    -- Calculate the most recent Sunday
    v_sun_date := v_today - (EXTRACT(DOW FROM v_today)::int * INTERVAL '1 day');

    RETURN QUERY
    SELECT jsonb_build_object(
        'daily_streaks_count', COALESCE(dst.daily_streaks_count, 0),
        'daily_streaks_max', v_max_streak,
        'daily_streaks_date_number', EXTRACT(DOW FROM days.day)::int + 1,
        'daily_streaks_created_at', dst.daily_streaks_created_at,
        'daily_streaks_date', to_char(days.day, 'YYYY-MM-DD'),
        'daily_streaks_status',
            CASE
                WHEN days.day < v_today AND dst.daily_streaks_created_at IS NULL THEN 'missed'
                WHEN days.day < v_today AND dst.daily_streaks_created_at IS NOT NULL THEN 'saved'
                WHEN days.day > v_today AND dst.daily_streaks_created_at IS NULL THEN 'future'
                ELSE 'today'
            END,
        'daily_streaks_reached', COALESCE(dst.daily_streaks_reached,FALSE),
        'daily_streaks_awarded', COALESCE(dst.daily_streaks_awarded,0.0)::NUMERIC,
        'redeem_code_details', jsonb_build_object(
            'redeem_code_id', rct.redeem_code_id,
            'redeem_code_value', rct.redeem_code_value,
            'redeem_code_expires', rct.redeem_code_expires
        )
    )
    FROM generate_series(v_sun_date, v_sun_date + interval '6 days', interval '1 day') AS days(day)
    LEFT JOIN public.daily_streaks_table dst
      ON dst.streak_date = days.day
     AND dst.users_id = p_user_id
     LEFT JOIN redeem_code_table rct ON rct.redeem_code_id = dst.redeem_code_id
    ORDER BY days.day;
END;
$function$;
DROP FUNCTION IF EXISTS public.apply_level_credit(uuid);
DROP FUNCTION IF EXISTS public._play_credit(uuid, numeric, text, timestamp with time zone, text);
DROP FUNCTION IF EXISTS public._user_level(uuid);
DROP FUNCTION IF EXISTS public._my_streak_config();
DROP FUNCTION IF EXISTS public._level_credit_rules();
DROP TABLE IF EXISTS public.level_credit_table;
COMMIT;
