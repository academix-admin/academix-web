-- schema:   public
-- function: play_credit_set_auto(p_on boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.play_credit_set_auto(p_on boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: the "Use play credit for entries" switch.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Credit.sign_in');
  END IF;
  INSERT INTO play_credit_setting_table (users_id, auto_use) VALUES (v_user, COALESCE(p_on, TRUE))
  ON CONFLICT (users_id) DO UPDATE SET auto_use = EXCLUDED.auto_use, updated_at = now();
  RETURN jsonb_build_object('status', 'Credit.saved', 'auto_use', COALESCE(p_on, TRUE));
END;
$function$

