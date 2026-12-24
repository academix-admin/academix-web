-- schema:   public
-- function: advert_report(p_view uuid, p_reason text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_report(p_view uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_campaign uuid; v_n int; v_pause int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_report_pause')::int, 5);
BEGIN
  SELECT campaign_id INTO v_campaign FROM advert_view_table WHERE view_id = p_view AND users_id = auth.uid();
  IF NOT FOUND OR coalesce(trim(p_reason), '') = '' THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  INSERT INTO advert_report_table (campaign_id, users_id, reason) VALUES (v_campaign, auth.uid(), left(trim(p_reason), 300)) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.reported'); END IF;
  UPDATE advert_campaign_table SET reports = reports + 1 WHERE campaign_id = v_campaign RETURNING reports INTO v_n;
  IF v_n >= v_pause THEN
    UPDATE advert_campaign_table SET review_status = 'waiting', review_note = 'Paused after reports', updated_at = now()
     WHERE campaign_id = v_campaign AND review_status = 'approved';
  END IF;
  RETURN jsonb_build_object('status', 'Advert.reported');
END $function$;
