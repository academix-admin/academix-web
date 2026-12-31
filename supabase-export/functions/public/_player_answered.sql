-- schema:   public
-- function: _player_answered(p_pool uuid, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._player_answered(p_pool uuid, p_user uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- Somebody (or this player) picked at least one answer. A question left to run out has a row but no pick.
  SELECT EXISTS (SELECT 1 FROM pools_question_table q
                   JOIN question_tracker_table t ON t.pools_question_id = q.pools_question_id
                   JOIN option_tracker_table o ON o.question_tracker_id = t.question_tracker_id
                  WHERE q.pools_id = p_pool AND (p_user IS NULL OR t.users_id = p_user))
$function$

