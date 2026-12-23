-- schema:   public
-- function: _play_credit_entry_code(p_user uuid, p_price numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._play_credit_entry_code(p_user uuid, p_price numeric)
 RETURNS TABLE(code_id uuid, code_value text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: the play credit for one entry, taken soonest-expiry first (a credit can pay part), made
-- into one entry code with a hold on each credit it came from. Nothing when there is no play credit.
DECLARE v_need numeric := p_price; v_take numeric; v_id uuid; v_value text; lot record;
BEGIN
  -- One entry at a time per player, so two joins cannot spend the same credit.
  PERFORM 1 FROM redeem_code_table WHERE users_id = p_user FOR UPDATE;
  FOR lot IN SELECT * FROM _play_credit_lots(p_user) l WHERE l.live
             ORDER BY l.expires NULLS LAST, l.created_at LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(lot.remaining, v_need);
    IF v_id IS NULL THEN
      v_value := 'ENTRY-' || upper(substr(md5(gen_random_uuid()::text), 1, 12));
      INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                     redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (v_value, 0, 'PLAY CREDIT', p_user, FALSE, NULL, 'ENTRY')
      RETURNING redeem_code_id INTO v_id;
    END IF;
    INSERT INTO play_credit_hold_table (users_id, source_code_id, entry_code_id, amount)
    VALUES (p_user, lot.code_id, v_id, v_take);
    v_need := v_need - v_take;
  END LOOP;
  IF v_id IS NULL THEN RETURN; END IF;
  UPDATE redeem_code_table SET redeem_code_amount = floor(p_price - v_need) WHERE redeem_code_id = v_id;
  code_id := v_id; code_value := v_value;
  RETURN NEXT;
END;
$function$;
