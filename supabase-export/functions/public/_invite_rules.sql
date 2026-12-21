-- schema:   public
-- function: _invite_rules()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._invite_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'share', 0.15,            -- of a friend's part of a paid pool's platform charge, for as long as they play (_earn_02: was 0.05)
    'first_quiz_each', 50,    -- play credit to the friend and to the inviter, after the friend's first paid quiz
    'deposit_rate', 0.10,     -- of the friend's first deposit, to the inviter as play credit...
    'deposit_cap', 300,       -- ...up to this
    'credit_days', 7)         -- play credit lasts this long
$function$;
