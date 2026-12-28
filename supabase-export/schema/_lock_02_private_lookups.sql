-- _lock_02_private_lookups (security pass, 28 Dec 2026). Signing in with a username asked get_user_login_record for the account and got its
-- email, phone, full name and date of birth, with no password: anyone who knew a username could read them. Now sign_in_contact gives the
-- email or phone back only with the right password, and recovery_contact gives a hint (a...5@gmail.com). Both count tries.
-- Functions that neither the website nor the app calls are shut to browsers (get_user_fields gave a player anyone's private fields).
-- The two old lookups are shut by _lock_03, once the website that no longer asks them is out. Rollback: _lock_02_private_lookups.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.sign_in_try_table (
  who   text NOT NULL,                       -- the account asked about, hashed with what was asked
  place text NOT NULL,                       -- the address it came from, hashed
  at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sign_in_try_who_idx ON public.sign_in_try_table (who, at);
CREATE INDEX IF NOT EXISTS sign_in_try_place_idx ON public.sign_in_try_table (place, at);
ALTER TABLE public.sign_in_try_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sign_in_try_table FROM PUBLIC, anon, authenticated;

-- Counts a try and says whether it may go on. From one place on one account: p_each in 15 minutes. One account from everywhere: 60 an hour.
-- One place on all accounts: 600 an hour (thousands of phones here share one address).
CREATE OR REPLACE FUNCTION public._sign_in_turn(p_kind text, p_check text, p_each int)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_who text := md5(p_kind || ':' || lower(coalesce(p_check, '')));
  v_place text := md5(p_kind || ':' || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-'));
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('sign_in:' || v_who));   -- one at a time for an account, so a burst cannot slip past the count
  DELETE FROM sign_in_try_table WHERE who = v_who AND at < now() - interval '1 day';
  IF (SELECT count(*) FROM sign_in_try_table WHERE who = v_who AND place = v_place AND at > now() - interval '15 minutes') >= p_each
     OR (SELECT count(*) FROM sign_in_try_table WHERE who = v_who AND at > now() - interval '1 hour') >= 60
     OR (SELECT count(*) FROM sign_in_try_table WHERE place = v_place AND at > now() - interval '1 hour') >= 600 THEN RETURN false; END IF;
  INSERT INTO sign_in_try_table (who, place) VALUES (v_who, v_place);
  RETURN true;
END $f$;

CREATE OR REPLACE FUNCTION public._sign_in_account(p_login_type text, p_login_check text)
 RETURNS TABLE(id uuid, kind text, contact text, hash text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT u.users_id, u.users_login_type, CASE u.users_login_type WHEN 'UserLoginType.email' THEN u.users_email WHEN 'UserLoginType.phone' THEN u.users_phone END, a.encrypted_password::text
    FROM users_table u JOIN auth.users a ON a.id = u.users_id
   WHERE (p_login_type = 'UserLoginType.email' AND u.users_email = p_login_check)
      OR (p_login_type = 'UserLoginType.phone' AND u.users_phone = p_login_check)
      OR (p_login_type = 'UserLoginType.username' AND u.users_username = p_login_check)
   LIMIT 1 $f$;

-- The email or phone to sign in with, for whoever has the password. No account and a wrong password get the same answer in the same time.
CREATE OR REPLACE FUNCTION public.sign_in_contact(p_login_type text, p_login_check text, p_password text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v record; v_ok boolean;
BEGIN
  IF length(coalesce(p_login_check, '')) NOT BETWEEN 1 AND 320 OR length(coalesce(p_password, '')) NOT BETWEEN 1 AND 200 THEN RETURN '{"status": "SignIn.wrong"}'; END IF;
  IF NOT _sign_in_turn('in', p_login_type || p_login_check, 10) THEN RETURN '{"status": "SignIn.wait"}'; END IF;
  SELECT * INTO v FROM _sign_in_account(p_login_type, p_login_check);
  v_ok := extensions.crypt(p_password, coalesce(nullif(v.hash, ''), '$2a$10$7EqJtq98hPqEX7fNZaFWoOhi5BWX4ZkF7c1Yq8e8m7eF1p1d4V6Zy')) = coalesce(nullif(v.hash, ''), '-');
  IF v_ok IS NOT TRUE OR v.contact IS NULL THEN RETURN '{"status": "SignIn.wrong"}'; END IF;
  DELETE FROM sign_in_try_table WHERE who = md5('in:' || lower(p_login_type || p_login_check));   -- the right password: the count starts again
  RETURN jsonb_build_object('status', 'SignIn.ok', 'type', v.kind, 'contact', v.contact);
END $f$;

-- Where a recovery code goes. A typed email or phone is already known to whoever typed it; for a username only a hint comes back, and
-- p_contact asks whether the one typed in full is the right one.
CREATE OR REPLACE FUNCTION public.recovery_contact(p_login_type text, p_login_check text, p_contact text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;
REVOKE ALL ON FUNCTION public._sign_in_turn(text, text, int), public._sign_in_account(text, text), public.sign_in_contact(text, text, text), public.recovery_contact(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sign_in_contact(text, text, text), public.recovery_contact(text, text, text) TO anon, authenticated;

-- Who marked which topic was readable by anybody, straight from the table. Only our functions read it now (as _lock_01 did for others).
DROP POLICY IF EXISTS ax_rpc_only_select ON public.topic_settings_table;
CREATE POLICY ax_rpc_only_select ON public.topic_settings_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

-- Someone who played as a visitor, or waits for a parent, can still sign in and get back in.
CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/(guardian_consent_(view|decide)|sign_in_contact|recovery_contact)$';
$function$;

CREATE OR REPLACE FUNCTION public.consent_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: what an account waiting for a guardian may still call (the consent screen and the session).
  SELECT coalesce(p_path, '') ~ '^/rpc/(guardian_consent_[a-z_]+|get_user_record|get_user_login_record|get_partial_user_record|sign_in_contact|recovery_contact|has_login_pin|session_[a-z_]+|register_session_device|get_my_sessions|revoke_my_session|location_gate|gate_new_session)$';
$function$;

-- What only the server or other functions call.
CREATE OR REPLACE FUNCTION public._internal_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT COALESCE(p_path, '') ~ '%'            -- an escaped address is never sent by our clients
      OR COALESCE(p_path, '') ~ '^/rpc/_'
      OR COALESCE(p_path, '') = ANY (SELECT '/rpc/' || n FROM unnest(ARRAY['activate_user_account', 'build_control', 'calibrate_wallet_floats', 'calibrate_wallet_settlement_rates', 'cancel_pool_quiz', 'charge_user_quiz_pool', 'commit_quiz_pool_entry', 'complete_pool_quiz', 'complete_pool_users_charge', 'count_accepted_questions', 'create_giveback_code', 'create_or_get_wallet_profile', 'create_or_join_public_quiz_pool', 'create_user_redeem_code', 'decontrol', 'delete_pool_quiz', 'end_pool_quiz', 'enforce_request', 'feed_set_official', 'fetch_general_content_check', 'fetch_user_activation_role', 'gamify_pool_quiz', 'generate_pool_code', 'generate_transaction_external_ref', 'generate_transaction_internal_ref', 'get_accepted_questions', 'get_adc_wallet_id', 'get_all_question_options', 'get_all_topic_questions', 'get_approval_checker', 'get_challenge_accepted', 'get_column_ownership', 'get_creator_categories', 'get_engagement_level_info_by_points', 'get_feature_status', 'get_fiat_wallet_by_currency', 'get_method_country_code', 'get_option_evaluation', 'get_pool_auth_code', 'get_pool_details', 'get_pool_question_options', 'get_quiz_available', 'get_quiz_content_check', 'get_quiz_status_check', 'get_refreshed_transaction', 'get_top_up_payment_methods', 'get_transaction_flutterwave_method', 'get_transaction_for_credit_retry', 'get_unreconciled_ledger_transactions', 'get_user_achievements_count', 'get_user_achievements_progress', 'get_user_fields', 'get_user_mission_progress', 'get_user_missions_count', 'get_user_topic_questions', 'grade_pool_quiz', 'handle_referral_payment', 'handle_user_payment', 'help_picture_ok', 'help_picture_room', 'ingest_ip_geo', 'latest_content_pagination', 'leave_active_quiz_pool', 'log_security_event', 'migrate_payment_method_network', 'new_option', 'pay_pool_quiz', 'permission_checker', 'picture_is_mine', 'picture_room', 'prepare_pools_questions', 'preserve_option_identity', 'reformat_text', 'request_ip_geo', 'resolve_flutterwave_method', 'reward_pool_quiz', 'save_control_details', 'set_transaction_retry_hash', 'settle_pool_quiz', 'start_pools_quiz', 'tsdf', 'tsid', 'update_pool_status', 'update_user_engagement_progress', 'update_user_payment', 'validate_quiz_pool_entry', 'verify_code_rule', 'write_bonus_ledger_entry', 'write_cashout_ledger_entry', 'write_deposit_ledger_entry', 'write_giveback_ledger_entry', 'write_quiz_ledger_entry', 'write_wallet_ledger_entry']) n);
$function$;

NOTIFY pgrst, 'reload schema';
COMMIT;
