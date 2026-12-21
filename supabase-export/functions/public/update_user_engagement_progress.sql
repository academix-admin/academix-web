-- schema:   public
-- function: update_user_engagement_progress(p_pool_member_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.update_user_engagement_progress(p_pool_member_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_01: progress is computed from the quiz records by get_user_engagement, so nothing is
-- accumulated here any more. Kept (same signature, same answer) because gamify_pool_quiz still calls
-- it through async_rpc. user_engagement_progress_table is left as it was, read by nothing.
BEGIN
  IF p_pool_member_id IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'Invalid input parameters');
  END IF;
  RETURN '{"status": "success"}'::jsonb;
END;
$function$

