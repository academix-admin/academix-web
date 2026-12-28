-- schema:   public
-- function: recovery_contact(p_login_type text, p_login_check text, p_contact text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.recovery_contact(p_login_type text, p_login_check text, p_contact text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v record; v_name text;
BEGIN
  IF length(coalesce(p_login_check, '')) NOT BETWEEN 1 AND 320 THEN RETURN '{"status": "Recovery.none"}'; END IF;
  IF NOT _sign_in_turn('back', p_login_type || p_login_check, 10) THEN RETURN '{"status": "Recovery.wait"}'; END IF;
  SELECT * INTO v FROM _sign_in_account(p_login_type, p_login_check);
  IF v.contact IS NULL OR (p_login_type <> 'UserLoginType.username' AND p_login_type <> v.kind) THEN RETURN '{"status": "Recovery.none"}'; END IF;
  v_name := split_part(v.contact, '@', 1);
  RETURN jsonb_build_object('status', 'Recovery.found', 'type', v.kind,
    'hint', CASE WHEN v.kind = 'UserLoginType.phone' THEN left(v.contact, 4) || ' ••• ' || right(v.contact, 3)
                 ELSE left(v_name, 1) || '•••' || CASE WHEN length(v_name) > 4 THEN right(v_name, 1) ELSE '' END || '@' || split_part(v.contact, '@', 2) END,
    'fits', p_login_type <> 'UserLoginType.username' OR lower(btrim(coalesce(p_contact, ''))) = lower(v.contact));
END $function$

