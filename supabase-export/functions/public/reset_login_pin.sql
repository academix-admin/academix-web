-- schema:   public
-- function: reset_login_pin(p_user_id uuid, p_session_id uuid, p_pin_hash text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reset_login_pin(p_user_id uuid, p_session_id uuid, p_pin_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_had boolean; v_hold timestamptz;
BEGIN
  IF p_user_id IS NULL OR p_session_id IS NULL OR COALESCE(p_pin_hash, '') !~ '^\$2[aby]\$' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PIN_RESET_REFUSED');
  END IF;
  -- 'otp' is what the sign-in service writes for every code it checks; a password or Google sign-in is not enough.
  IF NOT EXISTS (SELECT 1 FROM auth.sessions s JOIN auth.mfa_amr_claims a ON a.session_id = s.id
                  WHERE s.id = p_session_id AND s.user_id = p_user_id
                    AND a.authentication_method IN ('otp', 'recovery') AND a.created_at > now() - interval '10 minutes') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PIN_NEEDS_CODE');
  END IF;
  SELECT pin_hash IS NOT NULL INTO v_had FROM personal.users_login_pin_table WHERE users_id = p_user_id FOR UPDATE;
  -- A first PIN replaces nothing, so nothing waits.
  v_hold := CASE WHEN COALESCE(v_had, false) THEN now() + interval '24 hours' END;
  INSERT INTO personal.users_login_pin_table AS p (users_id, pin_hash, failed_attempts, locked_until, users_login_pin_updated_at, withdraw_hold_until)
  VALUES (p_user_id, p_pin_hash, 0, NULL, now()::text, v_hold)
  ON CONFLICT (users_id) DO UPDATE SET pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = NULL,
    users_login_pin_updated_at = excluded.users_login_pin_updated_at, withdraw_hold_until = COALESCE(excluded.withdraw_hold_until, p.withdraw_hold_until);
  PERFORM public.log_security_event('pin.reset', p_user_id, p_session_id, 'lambda', NULL, NULL, jsonb_build_object('withdraw_hold_until', v_hold));
  IF v_hold IS NOT NULL THEN PERFORM public._notify(p_user_id, 'pin_reset', 'pin_reset:' || extract(epoch FROM v_hold)::bigint, jsonb_build_object('until', v_hold)); END IF;
  RETURN jsonb_build_object('ok', true, 'withdraw_hold_until', v_hold);
END $function$

