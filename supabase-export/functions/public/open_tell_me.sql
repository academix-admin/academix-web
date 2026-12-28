-- schema:   public
-- function: open_tell_me(p_on boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.open_tell_me(p_on boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid();
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Open.sign_in'); END IF;
  IF NOT _share_is_adult(v_me) THEN RETURN jsonb_build_object('status', 'Open.adults'); END IF;
  IF p_on THEN INSERT INTO open_wait_table (users_id) VALUES (v_me) ON CONFLICT (users_id) DO UPDATE SET told_at = NULL;
  ELSE DELETE FROM open_wait_table WHERE users_id = v_me; END IF;
  RETURN jsonb_build_object('status', 'Open.ok', 'told', p_on);
END $function$

