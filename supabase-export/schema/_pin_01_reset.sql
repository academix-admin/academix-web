-- _pin_01_reset: a way back for a forgotten PIN (owner, 27 Dec 2026). A new PIN without the old one, only when THIS sign-in was proved by a
-- code sent to the person's email or phone in the last 10 minutes; the sign-in service keeps that proof (auth.mfa_amr_claims), so nothing the
-- phone says is trusted. Withdrawals then wait 24 hours, in case somebody else holds the phone: the owner sees it and has a day.
BEGIN;
ALTER TABLE personal.users_login_pin_table ADD COLUMN IF NOT EXISTS withdraw_hold_until timestamptz;
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
  ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
   'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset'));

CREATE OR REPLACE FUNCTION public.reset_login_pin(p_user_id uuid, p_session_id uuid, p_pin_hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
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
END $f$;
REVOKE ALL ON FUNCTION public.reset_login_pin(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reset_login_pin(uuid, uuid, text) TO service_role;

-- The rule itself, where a withdrawal is made: no page, app or service can go round it.
CREATE OR REPLACE FUNCTION public._withdraw_hold_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_until timestamptz;
BEGIN
  SELECT max(p.withdraw_hold_until) INTO v_until FROM public.payment_profile_table f JOIN personal.users_login_pin_table p ON p.users_id = f.users_id
   WHERE f.payment_profile_id IN (NEW.payment_profile_sender_id, NEW.payment_profile_receiver_id) AND p.withdraw_hold_until > now();
  -- make_payment reads the time after the colon to say when.
  IF v_until IS NOT NULL THEN RAISE EXCEPTION 'withdraw_hold:%', to_char(v_until AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') USING errcode = 'P0001'; END IF;
  RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION public._withdraw_hold_guard() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS withdraw_hold ON public.transaction_table;
CREATE TRIGGER withdraw_hold BEFORE INSERT ON public.transaction_table FOR EACH ROW
  WHEN (NEW.transaction_type = 'TransactionType.withdraw') EXECUTE FUNCTION public._withdraw_hold_guard();
COMMIT;
