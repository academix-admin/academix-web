-- schema:   public
-- function: first_game_offer()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.first_game_offer()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN is_guest() THEN '{"status":"First.none"}'::jsonb ELSE _first_game_offer(auth.uid()) END $function$

