-- _media_01: one store for the pictures people add (adverts first). Owner, 26 Dec 2026: "media addition is poor".
-- A picture is uploaded once and can never be changed or replaced, so what was checked is what people see. Before this an
-- advert carried any image link: the page behind it could change after the check, and the website's own rules hid it.
-- Rollback: _media_01_pictures.rollback.sql (keeps the bucket and its files).
BEGIN;
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('pictures', 'pictures', true, 2097152, ARRAY['image/jpeg', 'image/webp', 'image/png'])
ON CONFLICT (id) DO UPDATE SET public = true, file_size_limit = 2097152, allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Forty pictures a day each. The two pattern operators use storage's own index on names.
CREATE OR REPLACE FUNCTION public.picture_room() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT count(*) < 40 FROM storage.objects o
   WHERE o.bucket_id = 'pictures' AND o.name ~>=~ (auth.uid()::text || '/') AND o.name ~<~ (auth.uid()::text || '0')
     AND o.created_at > now() - interval '1 day' $$;
REVOKE ALL ON FUNCTION public.picture_room() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.picture_room() TO authenticated;

-- Into your own folder only, and only adding: no rule lets anyone change, replace or list them.
DROP POLICY IF EXISTS pictures_add ON storage.objects;
CREATE POLICY pictures_add ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'pictures' AND name ~ ('^' || (SELECT auth.uid())::text || '/[0-9a-f-]{36}[.](jpg|webp|png)$') AND (SELECT public.picture_room()));

CREATE OR REPLACE FUNCTION public.picture_is_mine(p_url text) RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT coalesce(p_url ~ ('^https://iewqfmkngcgayxbbnpiz[.]supabase[.]co/storage/v1/object/public/pictures/' || auth.uid()::text || '/[0-9a-f-]{36}[.](jpg|webp|png)$'), false) $$;
REVOKE ALL ON FUNCTION public.picture_is_mine(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.picture_is_mine(text) TO authenticated;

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
  IF coalesce(p->>'image_url', '') <> '' AND NOT picture_is_mine(p->>'image_url')
     AND NOT EXISTS (SELECT 1 FROM advert_campaign_table x WHERE x.campaign_id = v_id AND x.owner_id = v_user AND x.image_url = p->>'image_url') THEN
    RETURN jsonb_build_object('status', 'Ads.bad_picture');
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
COMMIT;
NOTIFY pgrst, 'reload schema';
