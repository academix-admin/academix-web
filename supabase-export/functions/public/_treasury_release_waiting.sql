-- schema:   public
-- function: _treasury_release_waiting()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_release_waiting()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c record; n int := 0; v_avail numeric;
BEGIN
  FOR c IN SELECT redeem_code_id, redeem_code_amount, redeem_code_source, users_id, redeem_code_expires FROM redeem_code_table
            WHERE redeem_code_backing = 'waiting' ORDER BY redeem_code_created_at FOR UPDATE LOOP
    SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
    EXIT WHEN v_avail < c.redeem_code_amount;
    PERFORM _treasury_post('mint', c.redeem_code_amount, coalesce(c.redeem_code_source, 'VOUCHER'), c.redeem_code_id, NULL, c.users_id, 'released from waiting');
    UPDATE credit_treasury_table SET waiting = GREATEST(waiting - c.redeem_code_amount, 0) WHERE currency = 'ADC';
    UPDATE redeem_code_table SET redeem_code_backing = 'backed', redeem_code_active = TRUE,
           redeem_code_expires = CASE WHEN redeem_code_expires IS NULL THEN NULL ELSE GREATEST(redeem_code_expires, now() + interval '7 days') END
     WHERE redeem_code_id = c.redeem_code_id;
    n := n + 1;
  END LOOP;
  RETURN n;
END $function$;
