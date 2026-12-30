-- _reset_launch: the launch reset (D16). RUN ONLY ON THE OWNER'S WORD, after _export_before_reset has run that day.
-- Then: SELECT bank_publish(<administrator id>); and refresh the mirror.
BEGIN;

CREATE TEMP TABLE _reset_counts (tbl text PRIMARY KEY, before bigint, after bigint) ON COMMIT DROP;
DO $r$
DECLARE
  v_admin uuid; v_n int; t text; v_left int; v_pass int; v_unclassified text[]; c bigint;
  v_keep text[] := ARRAY['_earned_roles_migration','_unused_category_group_table','achievements_table','age_table','country_table','daily_fact_table','engagement_levels_table','features_table','game_mode_table','gender_table','geo_blocklist','giveback_table','ip_geo_cache','language_table','mission_table','newsletter_table','payment_method_table','payment_wallet_table','platform_config_table','question_bank_category_table','question_bank_draft_table','question_bank_topic_table','question_time_table','question_type_table','redeem_code_rule_table','challenge_table','reward_table','role_requirements','roles_table','wallet_balance_table','users_table','users_settings_table','feed_topic_table','feed_setting_table','count_roll_table','help_article_table','help_key_table','picture_desk_table','goal_table','backup_run_table','grow_link_table','grow_play_table','reel_post_table','reel_setting_table','reel_table','story_end_table','subject_table'];
  v_clear text[] := ARRAY['achievements_progress_table','answer_report_table','contributor_earning_table','daily_streaks_table','flutterwave_customer_table','fraud_logs','friend_table','guardian_consent_table','invite_bonus_table','invite_earning_table','level_credit_table','media_operation_table','mission_progress_table','option_tracker_table','options_table','pairing_flag_table','payment_details_table','payment_profile_table','personalized_table','play_credit_hold_table','play_credit_setting_table','play_grant_table','pools_members_table','pools_question_serve_table','pools_question_table','pools_table','practice_answer_table','practice_round_table','prize_hold_table','question_correction_pay_table','question_correction_table','question_draft_log_table','question_tracker_table','questions_table','redeem_code_table','redeemable_table','redirect_consume_table','redirect_link_table','reports_table','role_grants','role_requests','seat_device_table','security_audit_log','session_devices','session_locks','share_answer_table','share_attempt_table','share_claim_table','share_comment_report_table','share_comment_table','share_group_member_table','share_group_table','share_option_table','share_question_table','share_quiz_table','share_reward_table','share_reward_winner_table','suspicious_activities','topic_category_table','topic_settings_table','topics_metrics_table','topics_table','transaction_table','user_engagement_progress_table','users_followers_table','wallet_ledger_table','scheduled_game_table','scheduled_game_pool_table','credit_treasury_table','credit_treasury_ledger_table','credit_pot_table','income_envelope_table','income_ledger_table','advert_campaign_table','advert_view_table','hunt_table','hunt_code_table','hunt_find_table','hunt_guess_table','ad_account_table','ad_account_ledger_table','advert_report_table','gift_code_table','gift_claim_table','label_ticket_table','label_worker_table','content_translator_table','content_translation_table','statement_turn_table','feed_quiz_table','feed_search_table','feed_seen_table','feed_taste_table','feed_mark_table','feed_event_table','notification_table','push_device_table','reminder_table','client_error_table','first_game_table','verified_table','verify_request_table','topic_count_table','maker_count_table','help_agent_table','help_look_table','help_status_table','open_wait_table','statement_turn_table','tell_us_line_table','tell_us_table','goal_done_table','sign_in_try_table','sign_up_ticket_table','feed_subject_taste_table','grow_from_table','grow_open_table','grow_run_table','grow_told_table','money_watch_run_table','money_watch_table','staff_change_table','staff_pass_table','staff_table'];
BEGIN
  -- 1. Exactly one administrator, who stays.
  SELECT count(*), min(u.users_id::text)::uuid INTO v_n, v_admin FROM users_table u JOIN roles_table r ON r.roles_id = u.roles_id WHERE r.roles_checker = 'Roles.administrator';
  IF v_n <> 1 THEN RAISE EXCEPTION 'RESET stopped: % administrators (expected 1)', v_n; END IF;
  PERFORM set_config('reset.admin', v_admin::text, true);

  -- 2. Every public table is classified, or nothing runs.
  SELECT array_agg(relname ORDER BY relname) INTO v_unclassified FROM pg_class
   WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' AND NOT (relname = ANY (v_keep) OR relname = ANY (v_clear));
  IF v_unclassified IS NOT NULL THEN RAISE EXCEPTION 'RESET stopped: tables not classified: %', v_unclassified; END IF;

  -- counts before
  FOREACH t IN ARRAY v_keep || v_clear LOOP
    EXECUTE format('SELECT count(*) FROM public.%I', t) INTO c;
    INSERT INTO _reset_counts VALUES (t, c, NULL);
  END LOOP;
  INSERT INTO _reset_counts VALUES ('auth.users', (SELECT count(*) FROM auth.users), NULL);

  -- 3. The append-only guards, off for this transaction only (D16: the one recorded exception).
  ALTER TABLE public.security_audit_log DISABLE TRIGGER security_audit_log_no_update;
  ALTER TABLE public.role_grants DISABLE TRIGGER role_grants_no_update_delete;
  ALTER TABLE public.role_grants DISABLE TRIGGER role_grants_no_truncate;
  ALTER TABLE public.transaction_table DISABLE TRIGGER quiz_void_instead_of_delete;
  ALTER TABLE public.credit_treasury_ledger_table DISABLE TRIGGER treasury_ledger_append_only;
  ALTER TABLE public.income_ledger_table DISABLE TRIGGER income_ledger_append_only;
  ALTER TABLE public.ad_account_ledger_table DISABLE TRIGGER ad_account_ledger_append_only;

  -- 4. People's activity, all of it (the administrator's too), retried until the foreign keys allow each table.
  UPDATE users_table SET transaction_id = NULL WHERE transaction_id IS NOT NULL;
  FOR v_pass IN 1..12 LOOP
    v_left := 0;
    FOREACH t IN ARRAY v_clear LOOP
      BEGIN
        EXECUTE format('DELETE FROM public.%I', t);
      EXCEPTION WHEN foreign_key_violation THEN v_left := v_left + 1;
      END;
    END LOOP;
    EXIT WHEN v_left = 0;
  END LOOP;
  IF v_left > 0 THEN RAISE EXCEPTION 'RESET stopped: % tables still blocked by foreign keys', v_left; END IF;

  -- 5. Every login but the administrator's (their profile, settings, balance and PIN go with them).
  DELETE FROM auth.users WHERE id <> v_admin;
  IF EXISTS (SELECT 1 FROM users_table WHERE users_id <> v_admin) THEN RAISE EXCEPTION 'RESET stopped: other profiles survived'; END IF;

  -- 6. Money back to zero: the administrator's test balance and the platform's sandbox wallets.
  UPDATE personal.users_balance_table SET users_balance_amount = 0 WHERE users_id = v_admin;
  UPDATE wallet_balance_table SET user_principal = 0, our_profit = 0, wallet_balance = 0;

  -- 7. The guards back on.
  ALTER TABLE public.security_audit_log ENABLE TRIGGER security_audit_log_no_update;
  ALTER TABLE public.role_grants ENABLE TRIGGER role_grants_no_update_delete;
  ALTER TABLE public.role_grants ENABLE TRIGGER role_grants_no_truncate;
  ALTER TABLE public.transaction_table ENABLE TRIGGER quiz_void_instead_of_delete;
  ALTER TABLE public.credit_treasury_ledger_table ENABLE TRIGGER treasury_ledger_append_only;
  ALTER TABLE public.income_ledger_table ENABLE TRIGGER income_ledger_append_only;
  ALTER TABLE public.ad_account_ledger_table ENABLE TRIGGER ad_account_ledger_append_only;

  -- counts after
  FOREACH t IN ARRAY v_keep || v_clear LOOP
    EXECUTE format('SELECT count(*) FROM public.%I', t) INTO c;
    UPDATE _reset_counts SET after = c WHERE tbl = t;
  END LOOP;
  UPDATE _reset_counts SET after = (SELECT count(*) FROM auth.users) WHERE tbl = 'auth.users';
  IF EXISTS (SELECT 1 FROM _reset_counts WHERE tbl = ANY (v_clear) AND after <> 0) THEN RAISE EXCEPTION 'RESET stopped: a cleared table is not empty'; END IF;
  IF EXISTS (SELECT 1 FROM _reset_counts WHERE tbl = ANY (v_keep) AND tbl NOT IN ('users_table', 'users_settings_table', 'question_bank_draft_table', 'question_bank_topic_table', 'question_bank_category_table') AND after <> before) THEN
    RAISE EXCEPTION 'RESET stopped: reference data changed: %', (SELECT string_agg(tbl, ',') FROM _reset_counts WHERE tbl = ANY (v_keep) AND tbl NOT IN ('users_table', 'users_settings_table', 'question_bank_draft_table', 'question_bank_topic_table', 'question_bank_category_table') AND after <> before);
  END IF;
END $r$;
COMMIT;
