-- schema:   public
-- function: hunt_fund(p_hunt uuid, p_amount numeric, p_source text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunt_fund(p_hunt uuid, p_amount numeric, p_source text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r jsonb; v_title text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  SELECT title INTO v_title FROM hunt_table WHERE hunt_id = p_hunt FOR UPDATE;
  IF NOT FOUND OR coalesce(p_amount, 0) <= 0 OR p_source NOT IN ('sponsor', 'owner') THEN RETURN jsonb_build_object('status', 'Hunt.bad_request'); END IF;
  r := public.treasury_fund(p_amount, p_source, coalesce(p_note, v_title), 'hunt');
  IF r->>'status' <> 'Treasury.ok' THEN RETURN jsonb_build_object('status', 'Hunt.failed'); END IF;
  UPDATE hunt_table SET budget = budget + p_amount, updated_at = now() WHERE hunt_id = p_hunt;
  RETURN jsonb_build_object('status', 'Hunt.funded', 'left', (SELECT budget - spent FROM hunt_table WHERE hunt_id = p_hunt));
END $function$

