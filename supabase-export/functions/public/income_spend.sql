-- schema:   public
-- function: income_spend(p_envelope text, p_amount numeric, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.income_spend(p_envelope text, p_amount numeric, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Income.not_allowed'); END IF;
  IF p_envelope IS NULL OR p_envelope = 'rewards' OR coalesce(p_amount, 0) <= 0 OR coalesce(trim(p_note), '') = ''
     OR NOT ((SELECT config_value FROM platform_config_table WHERE config_key = 'income_map')::jsonb ? p_envelope) THEN
    RETURN jsonb_build_object('status', 'Income.bad_request');
  END IF;
  RETURN jsonb_build_object('status', 'Income.ok', 'balance', _income_post('spend', p_envelope, p_amount, 'spend', NULL, auth.uid(), trim(p_note)));
END $function$;
