-- schema:   public
-- function: _prize_ladder(p_players integer, p_price numeric, p_part numeric, p_keep numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._prize_ladder(p_players integer, p_price numeric, p_part numeric, p_keep numeric)
 RETURNS TABLE(place integer, amount numeric)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  WITH k AS (
    SELECT p_players * p_price * (1 - p_keep / 100) AS money, floor(p_price * 0.1) AS least, (SELECT sum(1.0 / i) FROM generate_series(1, p_players) i) AS steps
  )
  SELECT i, floor(k.least
      + (k.money * (1 - p_part / 100) - p_players * k.least) * (p_players - i + 1) / (p_players * (p_players + 1) / 2.0)
      + k.money * p_part / 100 / (i * k.steps))
  FROM k, generate_series(1, p_players) i
$function$

