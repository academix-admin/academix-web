-- schema:   public
-- function: _treasury_on_seat()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_seat()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_amount numeric; v_backing text; v_pool uuid; v_price numeric;
BEGIN
  SELECT c.redeem_code_amount, c.redeem_code_backing INTO v_amount, v_backing FROM redeem_code_table c WHERE c.redeem_code_id = NEW.redeem_code_id;
  IF v_backing IS NULL OR v_backing = 'waiting' THEN RETURN NULL; END IF;
  SELECT m.pools_id, ch.challenge_price INTO v_pool, v_price FROM pools_members_table m
    JOIN pools_table p ON p.pools_id = m.pools_id JOIN challenge_table ch ON ch.challenge_id = p.challenge_id
   WHERE m.redeemable_id = NEW.redeemable_id LIMIT 1;
  PERFORM _treasury_post('spend', LEAST(v_amount, coalesce(v_price, v_amount)), v_backing, NEW.redeem_code_id, v_pool, NEW.users_id);
  RETURN NULL;
END $function$

