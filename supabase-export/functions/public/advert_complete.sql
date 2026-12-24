-- schema:   public
-- function: advert_complete(p_view uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_complete(p_view uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); v advert_view_table; c advert_campaign_table; v_code jsonb; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  SELECT * INTO v FROM advert_view_table WHERE view_id = p_view AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF v.completed_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'Advert.already'); END IF;
  SELECT * INTO c FROM advert_campaign_table WHERE campaign_id = v.campaign_id FOR UPDATE;
  IF now() < v.shown_at + make_interval(secs => c.view_seconds) THEN RETURN jsonb_build_object('status', 'Advert.too_soon'); END IF;
  IF now() > v.shown_at + interval '1 hour' THEN RETURN jsonb_build_object('status', 'Advert.expired'); END IF;
  IF v.placement <> 'rewarded' OR c.reward_per_view <= 0 THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.watched', 'reward', 0);
  END IF;
  IF NOT public._can_earn(v_user) THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.phone_needed');
  END IF;
  IF (SELECT count(*) FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0) >= v_cap THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.daily_done', 'cap', v_cap);
  END IF;
  IF c.viewer_budget - c.viewer_spent < c.reward_per_view THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.budget_done');
  END IF;
  v_code := public._play_credit(v_user, c.reward_per_view, 'ADVERT', now() + interval '30 days', 'ADVERT');
  IF v_code IS NULL THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.pot_empty');
  END IF;
  UPDATE advert_view_table SET completed_at = now(), reward = c.reward_per_view, redeem_code_id = (v_code->>'redeem_code_id')::uuid WHERE view_id = p_view;
  UPDATE advert_campaign_table SET viewer_spent = viewer_spent + c.reward_per_view, updated_at = now() WHERE campaign_id = c.campaign_id;
  RETURN jsonb_build_object('status', 'Advert.paid', 'reward', c.reward_per_view,
    'paid_today', (SELECT count(*) FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0), 'cap', v_cap);
END $function$;
