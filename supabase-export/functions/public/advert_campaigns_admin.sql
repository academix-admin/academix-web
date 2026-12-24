-- schema:   public
-- function: advert_campaigns_admin()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_campaigns_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'campaigns', coalesce((SELECT jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id),
      'taps', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.clicked_at IS NOT NULL),
      'paid_views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.reward > 0),
      'viewers', (SELECT count(DISTINCT users_id) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id)) ORDER BY c.created_at DESC)
    FROM advert_campaign_table c), '[]'::jsonb));
END $function$;
