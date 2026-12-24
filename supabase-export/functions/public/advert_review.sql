-- schema:   public
-- function: advert_review(p_campaign uuid, p_decision text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_review(p_campaign uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  IF p_decision NOT IN ('approved', 'rejected') OR (p_decision = 'rejected' AND coalesce(trim(p_note), '') = '') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  UPDATE advert_campaign_table SET review_status = p_decision, review_note = nullif(trim(coalesce(p_note, '')), ''), reviewed_by = auth.uid(),
         reports = CASE WHEN p_decision = 'approved' THEN 0 ELSE reports END, updated_at = now()
   WHERE campaign_id = p_campaign;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF p_decision = 'approved' THEN DELETE FROM advert_report_table WHERE campaign_id = p_campaign; END IF;
  RETURN jsonb_build_object('status', 'Advert.reviewed');
END $function$;
