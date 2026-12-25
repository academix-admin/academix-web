-- schema:   public
-- function: advert_campaign_fund(p_campaign uuid, p_amount numeric, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_campaign_fund(p_campaign uuid, p_amount numeric, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cut numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_advert_cut')::numeric, 0.40); r jsonb; v_adv text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  SELECT advertiser INTO v_adv FROM advert_campaign_table WHERE campaign_id = p_campaign FOR UPDATE;
  IF NOT FOUND OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  r := public.treasury_fund(p_amount, 'advert', coalesce(p_note, v_adv));
  IF r->>'status' <> 'Treasury.ok' THEN RETURN jsonb_build_object('status', 'Advert.failed'); END IF;
  UPDATE advert_campaign_table SET paid_total = paid_total + p_amount, viewer_budget = viewer_budget + round(p_amount * (1 - v_cut), 2), updated_at = now()
   WHERE campaign_id = p_campaign;
  RETURN jsonb_build_object('status', 'Advert.funded', 'viewer_budget', (SELECT viewer_budget - viewer_spent FROM advert_campaign_table WHERE campaign_id = p_campaign));
END $function$

