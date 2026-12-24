-- schema:   public
-- function: _credit_pot_share(p_pool uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_pot_share(p_pool uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH e AS (SELECT ch.challenge_price::numeric AS price FROM pools_table p JOIN challenge_table ch ON ch.challenge_id = p.challenge_id WHERE p.pools_id = p_pool),
       m AS (SELECT GREATEST(e.price - coalesce(s.cash, 0), 0) + coalesce(s.locked_part, 0) AS credit, e.price
               FROM pools_members_table pm CROSS JOIN e
               LEFT JOIN credit_seat_table s ON s.transaction_id = pm.transaction_id AND s.refunded_at IS NULL
              WHERE pm.pools_id = p_pool)
  SELECT CASE WHEN coalesce(sum(price), 0) <= 0 THEN 0 ELSE LEAST(GREATEST(sum(credit) / sum(price), 0), 1) END FROM m
$function$;
