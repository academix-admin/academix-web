BEGIN;
CREATE OR REPLACE FUNCTION public._internal_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT COALESCE(p_path, '') ~ '%'            -- an escaped address is never sent by our clients
      OR COALESCE(p_path, '') ~ '^/rpc/_'
      OR COALESCE(p_path, '') = ANY (SELECT '/rpc/' || n FROM unnest(ARRAY['activate_user_account', 'calibrate_wallet_floats', 'calibrate_wallet_settlement_rates', 'cancel_pool_quiz', 'commit_quiz_pool_entry', 'complete_pool_quiz', 'complete_pool_users_charge', 'create_giveback_code', 'create_or_get_wallet_profile', 'create_or_join_public_quiz_pool', 'create_user_redeem_code', 'delete_pool_quiz', 'end_pool_quiz', 'feed_set_official', 'gamify_pool_quiz', 'get_accepted_questions', 'get_all_question_options', 'get_method_country_code', 'get_option_evaluation', 'get_transaction_for_credit_retry', 'grade_pool_quiz', 'handle_referral_payment', 'handle_user_payment', 'ingest_ip_geo', 'leave_active_quiz_pool', 'log_security_event', 'migrate_payment_method_network', 'new_option', 'pay_pool_quiz', 'prepare_pools_questions', 'request_ip_geo', 'reward_pool_quiz', 'set_transaction_retry_hash', 'settle_pool_quiz', 'start_pools_quiz', 'update_pool_status', 'update_user_payment', 'write_bonus_ledger_entry', 'write_cashout_ledger_entry', 'write_deposit_ledger_entry', 'write_giveback_ledger_entry', 'write_quiz_ledger_entry', 'write_wallet_ledger_entry']) n);
$function$;
CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/guardian_consent_(view|decide)$';
$function$;
CREATE OR REPLACE FUNCTION public.consent_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: what an account waiting for a guardian may still call (the consent screen and the session).
  SELECT coalesce(p_path, '') ~ '^/rpc/(guardian_consent_[a-z_]+|get_user_record|get_user_login_record|get_partial_user_record|has_login_pin|session_[a-z_]+|register_session_device|get_my_sessions|revoke_my_session|location_gate|gate_new_session)$';
$function$;
DROP FUNCTION IF EXISTS public.sign_in_contact(text, text, text), public.recovery_contact(text, text, text), public._sign_in_account(text, text), public._sign_in_turn(text, text, int);
DROP TABLE IF EXISTS public.sign_in_try_table;
DROP POLICY IF EXISTS ax_rpc_only_select ON public.topic_settings_table;
NOTIFY pgrst, 'reload schema';
COMMIT;
