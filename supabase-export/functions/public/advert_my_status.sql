-- schema:   public
-- function: advert_my_status(p_campaign uuid, p_status text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_my_status(p_campaign uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF p_status NOT IN ('live', 'paused', 'ended') THEN RETURN jsonb_build_object('status', 'Ads.bad_request'); END IF;
  UPDATE advert_campaign_table SET status = p_status, updated_at = now() WHERE campaign_id = p_campaign AND owner_id = auth.uid() AND status <> 'ended';
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Ads.not_found'); END IF;
  RETURN jsonb_build_object('status', 'Ads.saved');
END $function$;
