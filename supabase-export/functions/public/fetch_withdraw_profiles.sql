-- schema:   public
-- function: fetch_withdraw_profiles(p_locale text, p_method_id uuid, p_limit_by integer, p_after_profiles jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.fetch_withdraw_profiles(p_locale text, p_method_id uuid, p_limit_by integer, p_after_profiles jsonb)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid;
    sortID TEXT;
  v_names text;
  v_rule boolean := public._withdraw_name_rule_on();
BEGIN
  -- [gate] server-authoritative identity via public.gate_check
  SELECT users_id INTO p_user_id FROM public.gate_check(NULL, p_locale);
    SELECT u.users_names INTO v_names FROM users_table u WHERE u.users_id = p_user_id;
    -- Extract sort ID from the passed JSONB object
    sortID := (p_after_profiles->>'sort_id')::TEXT;

    RETURN QUERY 
    SELECT jsonb_build_object(
      'payment_profile_id', ppt.payment_profile_id,
      'payment_method_id', ppt.payment_method_id,
      'payment_details', to_jsonb(pdt)  - 'payment_details_id',
      'users_id', ppt.users_id,
      -- [_tidy_01] a bank account in another name can't receive a withdrawal (_pay_04): say so before they pick it, not after.
      'own_name', (NOT v_rule OR coalesce(pm.payment_method_checker, '') <> 'PaymentMethod.bank_transfer' OR public._withdraw_name_ok(v_names, pdt.fullname)),
      'sort_created_id', ppt.sort_created_id
    )
    FROM payment_profile_table ppt 
    LEFT JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
    LEFT JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
    WHERE ppt.payment_profile_sell_active = TRUE
    AND ppt.payment_profile_receiver = FALSE
    AND ppt.users_id = p_user_id
    AND ppt.payment_method_id = p_method_id
    AND (sortID IS NULL 
    OR (ppt.sort_created_id)::TEXT > sortID::TEXT)
    ORDER BY (ppt.sort_created_id)::TEXT ASC
    LIMIT p_limit_by;

END;
$function$

