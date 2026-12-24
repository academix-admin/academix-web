-- schema:   public
-- function: _treasury_expire()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_expire()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE u uuid; l record; v_backing text; n int := 0;
BEGIN
  FOR u IN SELECT DISTINCT users_id FROM redeem_code_table
            WHERE redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy')
              AND (redeem_code_expires < now() OR NOT redeem_code_active) LOOP
    FOR l IN SELECT * FROM _play_credit_lots(u) WHERE NOT live LOOP
      SELECT redeem_code_backing INTO v_backing FROM redeem_code_table
       WHERE redeem_code_id = l.code_id AND redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy');
      CONTINUE WHEN v_backing IS NULL;
      -- still paying an entry that has not settled: leave it for tomorrow
      CONTINUE WHEN EXISTS (SELECT 1 FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                             WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending');
      IF l.remaining > 0 THEN
        PERFORM _treasury_post(CASE WHEN v_backing = 'legacy' THEN 'void' ELSE 'expire' END, l.remaining, v_backing, l.code_id, NULL, u);
      END IF;
      UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      n := n + 1;
    END LOOP;
  END LOOP;
  PERFORM _treasury_release_waiting();
  RETURN n;
END $function$;
