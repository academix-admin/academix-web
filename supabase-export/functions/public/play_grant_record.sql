-- schema:   public
-- function: play_grant_record(p_user uuid, p_session uuid, p_challenge uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.play_grant_record(p_user uuid, p_session uuid, p_challenge uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  UPDATE play_grant_table
  SET games = games + 1, spent = spent + COALESCE((SELECT ct.challenge_price FROM challenge_table ct WHERE ct.challenge_id = p_challenge), 0)
  WHERE session_id = p_session AND users_id = p_user
$function$;
