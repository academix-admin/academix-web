-- schema:   public
-- function: advert_review_queue()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_review_queue()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'adverts', coalesce((SELECT jsonb_agg(jsonb_build_object('campaign_id', c.campaign_id, 'title', c.title, 'body', c.body,
      'advertiser', c.advertiser, 'owner', (SELECT users_username FROM users_table u WHERE u.users_id = c.owner_id), 'image_url', c.image_url, 'link_url', c.link_url,
      'cta', c.cta, 'category', c.category, 'placement', c.placement, 'pricing', c.pricing, 'bid', c.bid, 'min_age', c.min_age, 'max_age', c.max_age,
      'reports', c.reports, 'review_note', c.review_note, 'created_at', c.created_at,
      'reasons', (SELECT coalesce(jsonb_agg(r.reason ORDER BY r.created_at DESC), '[]'::jsonb) FROM advert_report_table r WHERE r.campaign_id = c.campaign_id)) ORDER BY c.updated_at)
    FROM advert_campaign_table c WHERE c.review_status = 'waiting'), '[]'::jsonb));
END $function$;
