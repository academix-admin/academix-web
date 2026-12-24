-- schema:   public
-- function: treasury_fund(p_amount numeric, p_source text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Treasury.bad_request'); END IF;
  PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note);
  RETURN jsonb_build_object('status', 'Treasury.ok', 'today', public.credit_budget_today());
END $function$;
