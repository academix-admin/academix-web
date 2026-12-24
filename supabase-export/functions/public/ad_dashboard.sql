-- schema:   public
-- function: ad_dashboard()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.ad_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  RETURN jsonb_build_object('status', 'Ads.ok',
    'wallet', coalesce((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = v_user), 0),
    'account', coalesce((SELECT to_jsonb(a) - 'users_id' FROM ad_account_table a WHERE users_id = v_user), jsonb_build_object('balance', 0, 'funded_total', 0, 'spent_total', 0, 'returned_total', 0)),
    'min_fund', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_fund'),
    'min_bid_view', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_bid_view'),
    'min_bid_tap', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_bid_tap'),
    'adverts', coalesce((SELECT jsonb_agg(jsonb_build_object('campaign_id', c.campaign_id, 'title', c.title, 'body', c.body, 'advertiser', c.advertiser,
        'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'category', c.category, 'placement', c.placement, 'pricing', c.pricing, 'bid', c.bid,
        'min_age', c.min_age, 'max_age', c.max_age, 'countries', c.countries, 'languages', c.languages,
        'status', c.status, 'review_status', c.review_status, 'review_note', c.review_note, 'spent', c.owner_spent, 'created_at', c.created_at,
        'views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id),
        'completed', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.completed_at IS NOT NULL),
        'taps', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.clicked_at IS NOT NULL),
        'people', (SELECT count(DISTINCT users_id) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id)) ORDER BY c.created_at DESC)
      FROM advert_campaign_table c WHERE c.owner_id = v_user), '[]'::jsonb),
    'record', coalesce((SELECT jsonb_agg(jsonb_build_object('created_at', l.created_at, 'kind', l.kind, 'amount', l.amount, 'note', l.note, 'balance_after', l.balance_after) ORDER BY l.created_at DESC)
      FROM (SELECT * FROM ad_account_ledger_table WHERE users_id = v_user ORDER BY created_at DESC LIMIT 30) l), '[]'::jsonb));
END $function$;
