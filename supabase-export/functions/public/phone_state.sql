-- schema:   public
-- function: phone_state()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.phone_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_user uuid := auth.uid(); c personal.phone_code_table;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  SELECT * INTO c FROM personal.phone_code_table WHERE users_id = v_user ORDER BY sent_at DESC LIMIT 1;
  RETURN jsonb_build_object('status', 'Phone.ok', 'on', public._phone_code_on(), 'proved', public._phone_proved(v_user),
    'fixed', EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_user AND users_login_type = 'UserLoginType.phone'),
    'waiting', CASE WHEN c.used_at IS NULL AND c.tries < 5 AND c.sent_at > now() - interval '10 minutes'
                    THEN jsonb_build_object('phone', '+' || c.phone, 'again_in', greatest(0, ceil(60 - extract(epoch FROM now() - c.sent_at)))::int) END);
END $function$

