-- schema:   public
-- function: phone_code_check(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.phone_code_check(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_user uuid := auth.uid(); c personal.phone_code_table; v_old text;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  SELECT * INTO c FROM personal.phone_code_table WHERE users_id = v_user ORDER BY sent_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR c.used_at IS NOT NULL OR c.tries >= 5 OR c.sent_at < now() - interval '10 minutes' THEN RETURN jsonb_build_object('status', 'Phone.expired'); END IF;
  IF encode(extensions.digest(c.code_id::text || public._phone_digits(p_code), 'sha256'), 'hex') IS DISTINCT FROM c.code_hash THEN
    UPDATE personal.phone_code_table SET tries = tries + 1 WHERE code_id = c.code_id;
    RETURN jsonb_build_object('status', CASE WHEN c.tries >= 4 THEN 'Phone.expired' ELSE 'Phone.wrong' END, 'left', 4 - c.tries);
  END IF;
  UPDATE personal.phone_code_table SET used_at = now() WHERE code_id = c.code_id;
  BEGIN
    INSERT INTO personal.phone_proof_table AS f (users_id, phone) VALUES (v_user, c.phone)
    ON CONFLICT (users_id) DO UPDATE SET phone = excluded.phone, proved_at = now();
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Phone.taken'); END;
  SELECT users_phone INTO v_old FROM public.users_table WHERE users_id = v_user FOR UPDATE;
  IF public._phone_digits(v_old) IS DISTINCT FROM c.phone THEN UPDATE public.users_table SET users_phone = '+' || c.phone WHERE users_id = v_user; END IF;
  PERFORM public.log_security_event('phone.proved', v_user, nullif(auth.jwt()->>'session_id', '')::uuid, 'rpc', NULL, NULL,
    jsonb_build_object('ends', right(c.phone, 4), 'changed', public._phone_digits(v_old) IS DISTINCT FROM c.phone));
  RETURN jsonb_build_object('status', 'Phone.proved', 'phone', '+' || c.phone);
END $function$

