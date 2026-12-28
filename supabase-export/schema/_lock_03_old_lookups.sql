-- _lock_03_old_lookups: the lookups that gave a stranger someone's email, phone and date of birth are shut to browsers. Only after the website
-- that asks sign_in_contact and recovery_contact (_lock_02) is live. Rollback: _lock_03_old_lookups.rollback.sql.
BEGIN;
CREATE OR REPLACE FUNCTION public._internal_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT COALESCE(p_path, '') ~ '%'            -- an escaped address is never sent by our clients
      OR COALESCE(p_path, '') ~ '^/rpc/_'
      OR COALESCE(p_path, '') = ANY (SELECT '/rpc/' || n FROM unnest(ARRAY['activate_user_account', 'build_control', 'calibrate_wallet_floats', 'calibrate_wallet_settlement_rates', 'cancel_pool_quiz', 'charge_user_quiz_pool', 'commit_quiz_pool_entry', 'complete_pool_quiz', 'complete_pool_users_charge', 'count_accepted_questions', 'create_giveback_code', 'create_or_get_wallet_profile', 'create_or_join_public_quiz_pool', 'create_user_redeem_code', 'decontrol', 'delete_pool_quiz', 'end_pool_quiz', 'enforce_request', 'feed_set_official', 'fetch_general_content_check', 'fetch_user_activation_role', 'gamify_pool_quiz', 'generate_pool_code', 'generate_transaction_external_ref', 'generate_transaction_internal_ref', 'get_accepted_questions', 'get_adc_wallet_id', 'get_all_question_options', 'get_all_topic_questions', 'get_approval_checker', 'get_challenge_accepted', 'get_column_ownership', 'get_creator_categories', 'get_engagement_level_info_by_points', 'get_feature_status', 'get_fiat_wallet_by_currency', 'get_method_country_code', 'get_option_evaluation', 'get_partial_user_record', 'get_pool_auth_code', 'get_pool_details', 'get_pool_question_options', 'get_quiz_available', 'get_quiz_content_check', 'get_quiz_status_check', 'get_refreshed_transaction', 'get_top_up_payment_methods', 'get_transaction_flutterwave_method', 'get_transaction_for_credit_retry', 'get_unreconciled_ledger_transactions', 'get_user_achievements_count', 'get_user_achievements_progress', 'get_user_fields', 'get_user_login_record', 'get_user_mission_progress', 'get_user_missions_count', 'get_user_topic_questions', 'grade_pool_quiz', 'handle_referral_payment', 'handle_user_payment', 'help_picture_ok', 'help_picture_room', 'ingest_ip_geo', 'latest_content_pagination', 'leave_active_quiz_pool', 'log_security_event', 'migrate_payment_method_network', 'new_option', 'pay_pool_quiz', 'permission_checker', 'picture_is_mine', 'picture_room', 'prepare_pools_questions', 'preserve_option_identity', 'reformat_text', 'request_ip_geo', 'resolve_flutterwave_method', 'reward_pool_quiz', 'save_control_details', 'set_transaction_retry_hash', 'settle_pool_quiz', 'start_pools_quiz', 'tsdf', 'tsid', 'update_pool_status', 'update_user_engagement_progress', 'update_user_payment', 'validate_quiz_pool_entry', 'verify_code_rule', 'write_bonus_ledger_entry', 'write_cashout_ledger_entry', 'write_deposit_ledger_entry', 'write_giveback_ledger_entry', 'write_quiz_ledger_entry', 'write_wallet_ledger_entry']) n);
$function$;

NOTIFY pgrst, 'reload schema';
COMMIT;
