-- schema:   public
-- function: gift_end(p_gift uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gift_end(p_gift uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM gift_code_table WHERE gift_id = p_gift AND sponsor_id = auth.uid() AND status = 'live') THEN
    RETURN jsonb_build_object('status', 'Gift.not_found');
  END IF;
  RETURN jsonb_build_object('status', 'Gift.ended_by_you', 'returned', public._gift_close(p_gift));
END $function$

