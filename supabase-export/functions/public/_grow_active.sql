-- schema:   public
-- function: _grow_active(p_user uuid, p_from timestamp with time zone, p_to timestamp with time zone)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._grow_active(p_user uuid, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM feed_seen_table WHERE users_id = p_user AND answered_at >= p_from AND answered_at < p_to)
      OR EXISTS (SELECT 1 FROM share_attempt_table WHERE share_attempt_player = p_user AND share_attempt_started >= p_from AND share_attempt_started < p_to)
      OR EXISTS (SELECT 1 FROM practice_round_table WHERE users_id = p_user AND started_at >= p_from AND started_at < p_to)
      OR EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_owner = p_user AND share_quiz_created_at >= p_from AND share_quiz_created_at < p_to) $function$

