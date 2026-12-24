-- schema:   public
-- function: _play_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone, p_source text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._play_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, p_source)
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    WHEN raise_exception THEN
      IF SQLERRM = 'Credit.pot_empty' THEN RETURN NULL; END IF;   -- _treasury_03: no money in this reward's pot
      RAISE;
    END;
  END LOOP;
END;
$function$;
