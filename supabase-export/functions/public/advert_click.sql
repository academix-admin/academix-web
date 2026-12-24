-- schema:   public
-- function: advert_click(p_view uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
