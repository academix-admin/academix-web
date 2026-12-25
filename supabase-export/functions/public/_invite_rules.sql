-- schema:   public
-- function: _invite_rules()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._invite_rules()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'share', 0.15,            -- of a friend's part of a paid pool's platform charge, for as long as they play
    'first_quiz_each', CASE WHEN public._first_game_on() THEN 100 ELSE 50 END,   -- to the inviter
    'first_quiz_friend', CASE WHEN public._first_game_on() THEN 0 ELSE 50 END,   -- the friend had the first game free instead
    'deposit_rate', 0.10, 'deposit_cap', 300, 'credit_days', 7) $function$

