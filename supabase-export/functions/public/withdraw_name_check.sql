-- schema:   public
-- function: withdraw_name_check(p_user_id uuid, p_profile_id uuid, p_account_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.withdraw_name_check(p_user_id uuid, p_profile_id uuid, p_account_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_checker text; v_code text; v_number text; v_names text;
BEGIN
  IF NOT public._withdraw_name_rule_on() THEN RETURN jsonb_build_object('on', false, 'ok', true); END IF;
  SELECT pm.payment_method_checker, pdt.bank_code, pdt.account_number INTO v_checker, v_code, v_number
    FROM payment_profile_table ppt
    JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
    LEFT JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
   WHERE ppt.payment_profile_id = p_profile_id AND ppt.users_id = p_user_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('on', true, 'ok', false, 'reason', 'not_yours'); END IF;
  IF v_checker <> 'PaymentMethod.bank_transfer' THEN RETURN jsonb_build_object('on', true, 'ok', true, 'reason', 'not_a_bank_account'); END IF;
  IF p_account_name IS NULL THEN
    RETURN jsonb_build_object('on', true, 'ok', NULL, 'bank_code', v_code, 'account_number', v_number);
  END IF;
  SELECT users_names INTO v_names FROM users_table WHERE users_id = p_user_id;
  RETURN jsonb_build_object('on', true, 'ok', public._withdraw_name_ok(v_names, p_account_name));
END $function$

