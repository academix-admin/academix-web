-- schema:   public
-- function: advert_click(p_view uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.advert_click(p_view uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_link text; v_first boolean; ca advert_campaign_table; v_bal numeric;
BEGIN
  SELECT clicked_at IS NULL INTO v_first FROM advert_view_table v WHERE v.view_id = p_view AND v.users_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  UPDATE advert_view_table v SET clicked_at = coalesce(v.clicked_at, now()) WHERE v.view_id = p_view;
  -- _ads_01: the first tap on a player's pay-per-tap advert takes its bid (all to Academix)
  SELECT a.* INTO ca FROM advert_campaign_table a JOIN advert_view_table v ON v.campaign_id = a.campaign_id WHERE v.view_id = p_view;
  IF v_first AND ca.owner_id IS NOT NULL AND ca.pricing = 'tap' THEN
    SELECT balance INTO v_bal FROM ad_account_table WHERE users_id = ca.owner_id FOR UPDATE;
    IF coalesce(v_bal, 0) >= ca.bid THEN
      PERFORM public._ad_account_post(ca.owner_id, 'spend', ca.bid, ca.campaign_id, NULL, 'tap');
      PERFORM public._advert_income(ca.bid, ca.campaign_id);
      UPDATE advert_view_table SET charged = ca.bid WHERE view_id = p_view;
      UPDATE advert_campaign_table SET owner_spent = owner_spent + ca.bid, updated_at = now() WHERE campaign_id = ca.campaign_id;
    END IF;
  END IF;
  SELECT c.link_url INTO v_link FROM advert_campaign_table c JOIN advert_view_table v ON v.campaign_id = c.campaign_id WHERE v.view_id = p_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'link_url', v_link);
END $function$;
