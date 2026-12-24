BEGIN;
CREATE OR REPLACE FUNCTION public.advert_my_save(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); v_id uuid := nullif(p->>'campaign_id', '')::uuid; c advert_campaign_table;
        v_pricing text := coalesce(p->>'pricing', 'view'); v_bid numeric := coalesce((p->>'bid')::numeric, 0);
        v_min numeric; v_place text;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  IF coalesce(trim(p->>'title'), '') = '' OR length(p->>'title') > 80 OR length(coalesce(p->>'body', '')) > 300
     OR coalesce(p->>'category', '') NOT IN ('game', 'app', 'website', 'socials', 'product', 'event') OR v_pricing NOT IN ('view', 'tap')
     OR (coalesce(p->>'link_url', '') <> '' AND p->>'link_url' !~* '^https://') THEN
    RETURN jsonb_build_object('status', 'Ads.bad_request');
  END IF;
  v_min := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = CASE WHEN v_pricing = 'view' THEN 'advert_min_bid_view' ELSE 'advert_min_bid_tap' END)::numeric, 10);
  IF v_bid < v_min THEN RETURN jsonb_build_object('status', 'Ads.bid_too_low', 'min', v_min); END IF;
  v_place := CASE WHEN v_pricing = 'view' THEN 'rewarded' ELSE coalesce(nullif(p->>'placement', ''), 'home_banner') END;
  IF v_place NOT IN ('rewarded', 'home_banner', 'between_rounds') OR (v_pricing = 'tap' AND v_place = 'rewarded') THEN RETURN jsonb_build_object('status', 'Ads.bad_request'); END IF;
  IF v_id IS NULL THEN
    INSERT INTO advert_campaign_table (owner_id, advertiser, title, body, image_url, link_url, cta, category, placement, pricing, bid, min_age, max_age,
                                       countries, languages, view_seconds, reward_per_view, per_user_daily, status, review_status, created_by)
    VALUES (v_user, coalesce(nullif(trim(p->>'advertiser'), ''), (SELECT users_username FROM users_table WHERE users_id = v_user)), trim(p->>'title'), p->>'body',
            p->>'image_url', nullif(p->>'link_url', ''), p->>'cta', p->>'category', v_place, v_pricing, v_bid,
            GREATEST(coalesce((p->>'min_age')::int, 0), 0), (p->>'max_age')::int,
            (CASE WHEN coalesce((p->>'my_country')::boolean, false) THEN ARRAY[(SELECT country_id FROM users_table WHERE users_id = v_user)] ELSE (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'countries') x) END), (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'languages') x),
            15, 0, 3, 'live', 'waiting', v_user)
    RETURNING campaign_id INTO v_id;
  ELSE
    SELECT * INTO c FROM advert_campaign_table WHERE campaign_id = v_id AND owner_id = v_user FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Ads.not_found'); END IF;
    UPDATE advert_campaign_table SET advertiser = coalesce(nullif(trim(p->>'advertiser'), ''), advertiser), title = trim(p->>'title'), body = p->>'body',
           image_url = p->>'image_url', link_url = nullif(p->>'link_url', ''), cta = p->>'cta', category = p->>'category', placement = v_place, pricing = v_pricing,
           bid = v_bid, min_age = GREATEST(coalesce((p->>'min_age')::int, 0), 0), max_age = (p->>'max_age')::int,
           countries = (CASE WHEN coalesce((p->>'my_country')::boolean, false) THEN ARRAY[(SELECT country_id FROM users_table WHERE users_id = v_user)] ELSE (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'countries') x) END),
           languages = (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'languages') x),
           review_status = CASE WHEN c.title IS DISTINCT FROM trim(p->>'title') OR c.body IS DISTINCT FROM p->>'body' OR c.image_url IS DISTINCT FROM p->>'image_url'
                                     OR c.link_url IS DISTINCT FROM nullif(p->>'link_url', '') OR c.category IS DISTINCT FROM p->>'category'
                                     OR c.min_age IS DISTINCT FROM GREATEST(coalesce((p->>'min_age')::int, 0), 0)
                                THEN 'waiting' ELSE review_status END,
           updated_at = now()
     WHERE campaign_id = v_id;
  END IF;
  RETURN jsonb_build_object('status', 'Ads.saved', 'campaign_id', v_id, 'review_status', (SELECT review_status FROM advert_campaign_table WHERE campaign_id = v_id));
END $function$;
DO $t$ DECLARE u uuid; r jsonb; v_c uuid;
BEGIN
  SELECT users_id, country_id INTO u, v_c FROM users_table WHERE country_id IS NOT NULL LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  r := advert_my_save('{"title":"Mine only","category":"app","pricing":"view","bid":10,"my_country":true}');
  IF (SELECT countries FROM advert_campaign_table WHERE campaign_id = (r->>'campaign_id')::uuid) <> ARRAY[v_c] THEN RAISE EXCEPTION 'TEST my country %', r; END IF;
  r := advert_my_save('{"title":"Everyone","category":"app","pricing":"view","bid":10}');
  IF (SELECT countries FROM advert_campaign_table WHERE campaign_id = (r->>'campaign_id')::uuid) IS NOT NULL THEN RAISE EXCEPTION 'TEST everyone'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK my_country sets the advertiser''s country; none leaves everyone';
END $t$;
ROLLBACK;
