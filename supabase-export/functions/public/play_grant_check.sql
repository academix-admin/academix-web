-- schema:   public
-- function: play_grant_check(p_user uuid, p_session uuid, p_challenge uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.play_grant_check(p_user uuid, p_session uuid, p_challenge uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM play_grant_table g
    WHERE g.session_id = p_session AND g.users_id = p_user AND g.expires_at > now()
      AND g.games < (public._play_grant_rules()->>'games')::int
      AND g.spent + COALESCE((SELECT ct.challenge_price FROM challenge_table ct WHERE ct.challenge_id = p_challenge), 0)
          <= (public._play_grant_rules()->>'coins')::numeric)
$function$

