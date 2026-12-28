-- schema:   public
-- function: sign_in_contact(p_login_type text, p_login_check text, p_password text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.sign_in_contact(p_login_type text, p_login_check text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v record; v_ok boolean;
BEGIN
  IF length(coalesce(p_login_check, '')) NOT BETWEEN 1 AND 320 OR length(coalesce(p_password, '')) NOT BETWEEN 1 AND 200 THEN RETURN '{"status": "SignIn.wrong"}'; END IF;
  IF NOT _sign_in_turn('in', p_login_type || p_login_check, 10) THEN RETURN '{"status": "SignIn.wait"}'; END IF;
  SELECT * INTO v FROM _sign_in_account(p_login_type, p_login_check);
  v_ok := extensions.crypt(p_password, coalesce(nullif(v.hash, ''), '$2a$10$7EqJtq98hPqEX7fNZaFWoOhi5BWX4ZkF7c1Yq8e8m7eF1p1d4V6Zy')) = coalesce(nullif(v.hash, ''), '-');
  IF v_ok IS NOT TRUE OR v.contact IS NULL THEN RETURN '{"status": "SignIn.wrong"}'; END IF;
  DELETE FROM sign_in_try_table WHERE who = md5('in:' || lower(p_login_type || p_login_check));   -- the right password: the count starts again
  RETURN jsonb_build_object('status', 'SignIn.ok', 'type', v.kind, 'contact', v.contact);
END $function$

