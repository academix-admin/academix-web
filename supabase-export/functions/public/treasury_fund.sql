-- schema:   public
-- function: treasury_fund(p_amount numeric, p_source text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_released int;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Treasury.bad_request'); END IF;
  PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note);
  v_released := _treasury_release_waiting();
  RETURN jsonb_build_object('status', 'Treasury.ok', 'released', v_released) || (SELECT to_jsonb(t) - 'currency' FROM credit_treasury_table t WHERE currency = 'ADC');
END $function$;
