-- schema:   public
-- function: get_user_engagement(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
    v_info JSONB;  -- _rewards_01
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

    v_info := get_engagement_level_info_by_points(v.points, p_locale);
    result := jsonb_set(result, '{user_engagement_details}', jsonb_build_object(
      'user_engagement_progress_points_details', v_info,
      'user_engagement_progress_questions',      v.correct,
      'user_engagement_progress_quiz_count',     v.quizzes,
      'user_engagement_progress_time',           v.time_used,
      'user_engagement_total_time',              v.time_allowed,
      'user_engagement_total_questions',         v.questions,
      'user_engagement_progress_win_count',      v.top,
      -- _rewards_01: the play credit your latest level gave (a code, valid 7 days), and what the
      -- next level pays. Home's level card shows both.
      'user_engagement_level_credit', (
        SELECT jsonb_build_object(
          'level', lc.level,
          'amount', lc.amount,
          'redeem_code_id', rct.redeem_code_id,
          'redeem_code_value', rct.redeem_code_value,
          'redeem_code_expires', rct.redeem_code_expires,
          'used', (NOT rct.redeem_code_active) OR EXISTS (SELECT 1 FROM redeemable_table rt WHERE rt.redeem_code_id = rct.redeem_code_id),
          'expired', rct.redeem_code_expires IS NOT NULL AND rct.redeem_code_expires <= now()
        )
        FROM level_credit_table lc
        JOIN redeem_code_table rct ON rct.redeem_code_id = lc.redeem_code_id
        WHERE p_user_id IS NOT NULL AND lc.users_id = p_user_id AND NOT lc.baseline
        ORDER BY lc.level DESC
        LIMIT 1
      ),
      'user_engagement_next_level_credit',
        CASE WHEN v_info->>'next_engagement_levels_id' IS NULL THEN NULL
             ELSE (v_info->>'next_engagement_levels_id')::numeric * (public._level_credit_rules()->>'per_level')::numeric END
    ), false);
    result := jsonb_set(result, '{status}', '"EngagementStatus.success"', false);
    RETURN result;
EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"EngagementStatus.error"', false);
        RETURN result;
END;
$function$

