-- schema:   public
-- function: advert_next(p_placement text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_next(p_placement text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); c advert_campaign_table; v_view uuid; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_paid_today int; v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Advert.not_signed_in'); END IF;
  IF p_placement NOT IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  IF p_placement = 'rewarded' THEN
    SELECT count(*) INTO v_paid_today FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0;
    IF v_paid_today >= v_cap THEN RETURN jsonb_build_object('status', 'Advert.daily_done', 'cap', v_cap); END IF;
  END IF;
  -- _ads_01: approved adverts the player fits; a player's own advert can afford one more result; best bid x performance first
  SELECT * INTO c FROM advert_campaign_table a
   WHERE a.status = 'live' AND a.review_status = 'approved' AND a.placement = p_placement AND a.starts_at <= now() AND (a.ends_at IS NULL OR a.ends_at > now())
     AND (CASE WHEN a.owner_id IS NULL THEN (p_placement <> 'rewarded' OR a.viewer_budget - a.viewer_spent >= a.reward_per_view)
               ELSE coalesce((SELECT balance FROM ad_account_table WHERE users_id = a.owner_id), 0) >= a.bid END)
     AND (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day) < a.per_user_daily
     AND public._advert_fits(a, v_user)
   ORDER BY (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day),
            CASE WHEN a.owner_id IS NULL THEN 0 ELSE a.bid * (
              CASE WHEN a.pricing = 'view'
                   THEN ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.completed_at IS NOT NULL) + 5.0)
                        / ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id) + 10.0)
                   ELSE ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.clicked_at IS NOT NULL) + 1.0)
                        / ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id) + 20.0) END) END DESC,
            random()
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.none'); END IF;
  INSERT INTO advert_view_table (campaign_id, users_id, placement) VALUES (c.campaign_id, v_user, p_placement) RETURNING view_id INTO v_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'view_id', v_view, 'advertiser', c.advertiser, 'title', c.title, 'body', c.body,
    'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'view_seconds', c.view_seconds,
    'reward', CASE WHEN p_placement <> 'rewarded' THEN 0 WHEN c.owner_id IS NULL THEN c.reward_per_view ELSE round(c.bid * 0.6, 2) END,
    'campaign_id', c.campaign_id, 'category', c.category, 'own', false,
    'paid_today', coalesce(v_paid_today, 0), 'cap', v_cap, 'can_earn', public._can_earn(v_user));
END $function$

