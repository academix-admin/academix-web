-- schema:   public
-- function: advert_campaign_save(p jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_campaign_save(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_id uuid := nullif(p->>'campaign_id', '')::uuid;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  IF coalesce(trim(p->>'advertiser'), '') = '' OR coalesce(trim(p->>'title'), '') = '' OR coalesce(p->>'placement', '') NOT IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds') THEN
    RETURN jsonb_build_object('status', 'Advert.bad_request');
  END IF;
  IF v_id IS NULL THEN
    INSERT INTO advert_campaign_table (advertiser, title, body, image_url, link_url, cta, placement, view_seconds, reward_per_view, per_user_daily, starts_at, ends_at, status, created_by)
    VALUES (trim(p->>'advertiser'), trim(p->>'title'), p->>'body', p->>'image_url', p->>'link_url', p->>'cta', p->>'placement',
            coalesce((p->>'view_seconds')::int, 15), coalesce((p->>'reward_per_view')::numeric, 10), coalesce((p->>'per_user_daily')::int, 3),
            coalesce((p->>'starts_at')::timestamptz, now()), (p->>'ends_at')::timestamptz, coalesce(p->>'status', 'draft'), auth.uid())
    RETURNING campaign_id INTO v_id;
  ELSE
    UPDATE advert_campaign_table SET advertiser = trim(p->>'advertiser'), title = trim(p->>'title'), body = p->>'body', image_url = p->>'image_url',
           link_url = p->>'link_url', cta = p->>'cta', placement = p->>'placement', view_seconds = coalesce((p->>'view_seconds')::int, view_seconds),
           reward_per_view = coalesce((p->>'reward_per_view')::numeric, reward_per_view), per_user_daily = coalesce((p->>'per_user_daily')::int, per_user_daily),
           starts_at = coalesce((p->>'starts_at')::timestamptz, starts_at), ends_at = (p->>'ends_at')::timestamptz, status = coalesce(p->>'status', status), updated_at = now()
     WHERE campaign_id = v_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Advert.saved', 'campaign_id', v_id);
END $function$;
