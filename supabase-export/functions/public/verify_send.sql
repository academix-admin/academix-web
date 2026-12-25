-- schema:   public
-- function: verify_send(p_kind text, p_link text, p_number text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_send(p_kind text, p_link text, p_number text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); v_link text := btrim(coalesce(p_link, '')); v_number text := upper(regexp_replace(coalesce(p_number, ''), '[^A-Za-z0-9]', '', 'g'));
BEGIN
  IF NOT coalesce(_share_is_adult(v_uid), false) THEN RETURN '{"status": "Verify.adults_only"}'; END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('person', 'business') THEN RETURN '{"status": "Verify.bad_kind"}'; END IF;
  IF v_link !~* '^https?://' THEN v_link := 'https://' || v_link; END IF;
  -- An ordinary web address: no sign-in part, port or odd characters, so what an examiner opens is what they see.
  IF char_length(v_link) > 200 OR v_link !~* '^https?://([a-z0-9-]+\.)+[a-z]{2,}(/[A-Za-z0-9._~/?=&%@+-]*)?$' THEN RETURN '{"status": "Verify.bad_link"}'; END IF;
  IF p_kind = 'business' AND v_number !~ '^(RC|BN|IT|LP|LLP)?[0-9]{3,9}$' THEN RETURN '{"status": "Verify.bad_number"}'; END IF;
  IF _seal(v_uid) IS NOT NULL THEN RETURN '{"status": "Verify.already"}'; END IF;
  IF (SELECT count(*) FROM verify_request_table WHERE users_id = v_uid AND created_at > now() - interval '30 days') >= 5 THEN RETURN '{"status": "Verify.too_many"}'; END IF;
  INSERT INTO verify_request_table (users_id, kind, link, number) VALUES (v_uid, p_kind, v_link, CASE WHEN p_kind = 'business' THEN v_number END) ON CONFLICT DO NOTHING;
  RETURN CASE WHEN FOUND THEN '{"status": "Verify.ok"}' ELSE '{"status": "Verify.waiting"}' END::jsonb;
END $function$

