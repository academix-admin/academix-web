-- schema:   public
-- function: _internal_path(p_path text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._internal_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT COALESCE(p_path, '') ~ '%'            -- an escaped address is never sent by our clients
      OR COALESCE(p_path, '') ~ '^/rpc/_'
      OR COALESCE(p_path, '') = ANY (SELECT '/rpc/' || n FROM unnest(ARRAY['activate_user_account', 'calibrate_wallet_floats', 'calibrate_wallet_settlement_rates', 'cancel_pool_quiz', 'commit_quiz_pool_entry', 'complete_pool_quiz', 'complete_pool_users_charge', 'create_giveback_code', 'create_or_get_wallet_profile', 'create_or_join_public_quiz_pool', 'create_user_redeem_code', 'delete_pool_quiz', 'end_pool_quiz', 'feed_set_official', 'gamify_pool_quiz', 'get_accepted_questions', 'get_all_question_options', 'get_method_country_code', 'get_option_evaluation', 'get_transaction_for_credit_retry', 'grade_pool_quiz', 'handle_referral_payment', 'handle_user_payment', 'ingest_ip_geo', 'leave_active_quiz_pool', 'log_security_event', 'migrate_payment_method_network', 'new_option', 'pay_pool_quiz', 'prepare_pools_questions', 'request_ip_geo', 'reward_pool_quiz', 'set_transaction_retry_hash', 'settle_pool_quiz', 'start_pools_quiz', 'update_pool_status', 'update_user_payment', 'write_bonus_ledger_entry', 'write_cashout_ledger_entry', 'write_deposit_ledger_entry', 'write_giveback_ledger_entry', 'write_quiz_ledger_entry', 'write_wallet_ledger_entry']) n);
$function$

