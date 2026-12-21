-- _results_05: correct _results_01's get_user_daily_performance (21 Dec 2026). pools_completed_at is a
-- text column; _results_01 compared it to a timestamp without the cast, so the function raised
-- "operator does not exist: text >= timestamp with time zone" and Home's Last 24 hours failed.
-- Rollback: re-apply _results_01's version (or the mirror before this file).
BEGIN;

CREATE OR REPLACE FUNCTION public.get_user_daily_performance(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "error": null, "user_daily_performance": null, "called": "11500"}';
    quiz_count int;
    total_earning NUMERIC;
BEGIN

    -- Get count of quizzes and total earnings for the user in the last 24 hours
    SELECT  
      COUNT(pmt.pools_members_id),
      COALESCE(SUM(pmt.pools_members_paid_amount) FILTER (WHERE pmt.pools_members_paid_amount > 0), 0)
    INTO quiz_count, total_earning
    FROM pools_members_table pmt 
    LEFT JOIN pools_table pt ON pmt.pools_id = pt.pools_id
    WHERE pmt.users_id = p_user_id
    AND pt.pools_completed_at IS NOT NULL
    -- _results_01: the last 24 hours of FINISHED quizzes (it counted by when the member joined,
    -- so a quiz joined yesterday and finished today was left out).
    AND pt.pools_completed_at::TIMESTAMPTZ >= NOW() - INTERVAL '24 hours';  -- _results_05: the column is text

    -- Build the result JSON
    result := jsonb_set(result, '{user_daily_performance}', jsonb_build_object(
      'daily_performance_for_quiz', quiz_count,
      'daily_performance_for_earning', total_earning
    ), false);
    
    result := jsonb_set(result, '{status}', '"PerformanceStatus.success"', false);

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"PerformanceStatus.error"', false);
        RETURN result;
END;
$function$;

COMMIT;
