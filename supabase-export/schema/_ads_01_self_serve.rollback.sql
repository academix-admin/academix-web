BEGIN;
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
  SELECT * INTO c FROM advert_campaign_table a
   WHERE a.status = 'live' AND a.placement = p_placement AND a.starts_at <= now() AND (a.ends_at IS NULL OR a.ends_at > now())
     AND (p_placement <> 'rewarded' OR a.viewer_budget - a.viewer_spent >= a.reward_per_view)
     AND (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day) < a.per_user_daily
   ORDER BY (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day), random()
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.none'); END IF;
  INSERT INTO advert_view_table (campaign_id, users_id, placement) VALUES (c.campaign_id, v_user, p_placement) RETURNING view_id INTO v_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'view_id', v_view, 'advertiser', c.advertiser, 'title', c.title, 'body', c.body,
    'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'view_seconds', c.view_seconds,
    'reward', CASE WHEN p_placement = 'rewarded' THEN c.reward_per_view ELSE 0 END,
    'paid_today', coalesce(v_paid_today, 0), 'cap', v_cap, 'can_earn', public._can_earn(v_user));
END $function$;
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
CREATE OR REPLACE FUNCTION public.advert_click(p_view uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_link text;
BEGIN
  UPDATE advert_view_table v SET clicked_at = coalesce(v.clicked_at, now()) WHERE v.view_id = p_view AND v.users_id = auth.uid();
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  SELECT c.link_url INTO v_link FROM advert_campaign_table c JOIN advert_view_table v ON v.campaign_id = c.campaign_id WHERE v.view_id = p_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'link_url', v_link);
END $function$;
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

DROP FUNCTION IF EXISTS public.ad_account_fund(numeric); DROP FUNCTION IF EXISTS public.ad_account_return(numeric); DROP FUNCTION IF EXISTS public.advert_my_save(jsonb);
DROP FUNCTION IF EXISTS public.advert_my_status(uuid, text); DROP FUNCTION IF EXISTS public.ad_dashboard(); DROP FUNCTION IF EXISTS public.advert_report(uuid, text);
DROP FUNCTION IF EXISTS public.advert_review_queue(); DROP FUNCTION IF EXISTS public.advert_review(uuid, text, text);
DROP FUNCTION IF EXISTS public._advert_fits(public.advert_campaign_table, uuid); DROP FUNCTION IF EXISTS public._advert_income(numeric, uuid);
DROP FUNCTION IF EXISTS public._user_age(uuid); DROP FUNCTION IF EXISTS public._ad_account_post(uuid, text, numeric, uuid, uuid, text);
-- money already in advert balances must be returned before this rollback: it refuses otherwise
DO $r$ BEGIN IF EXISTS (SELECT 1 FROM public.ad_account_table WHERE balance > 0) THEN RAISE EXCEPTION 'advert balances hold money; return them first'; END IF; END $r$;
DROP TABLE IF EXISTS public.advert_report_table; DROP TABLE IF EXISTS public.ad_account_ledger_table; DROP TABLE IF EXISTS public.ad_account_table;
ALTER TABLE public.advert_view_table DROP COLUMN IF EXISTS charged;
ALTER TABLE public.advert_campaign_table DROP CONSTRAINT IF EXISTS advert_pricing_ok, DROP CONSTRAINT IF EXISTS advert_review_ok, DROP CONSTRAINT IF EXISTS advert_category_ok,
  DROP COLUMN IF EXISTS owner_id, DROP COLUMN IF EXISTS category, DROP COLUMN IF EXISTS pricing, DROP COLUMN IF EXISTS bid, DROP COLUMN IF EXISTS min_age,
  DROP COLUMN IF EXISTS max_age, DROP COLUMN IF EXISTS countries, DROP COLUMN IF EXISTS languages, DROP COLUMN IF EXISTS review_status, DROP COLUMN IF EXISTS review_note,
  DROP COLUMN IF EXISTS reviewed_by, DROP COLUMN IF EXISTS reports, DROP COLUMN IF EXISTS owner_spent;
DELETE FROM public.platform_config_table WHERE config_key IN ('advert_min_bid_view', 'advert_min_bid_tap', 'advert_report_pause', 'advert_min_fund');
COMMIT;
