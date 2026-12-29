-- Player 1 ("Player1 Test") has two bank accounts and one phone account; player 4 wrote and checked the twelve questions; one game is over.
SET LOCAL session_replication_role = replica;
INSERT INTO payment_method_table (payment_method_id, payment_wallet_id, payment_method_checker, payment_method_identity) VALUES ('00000000-0000-0000-0000-0000000000d7', gen_random_uuid(), 'PaymentMethod.bank_transfer', '{"en":"Bank"}'), ('00000000-0000-0000-0000-0000000000d8', gen_random_uuid(), 'PaymentMethod.mobile_money', '{"en":"Phone"}');
UPDATE users_table SET users_names = 'Ada Test' WHERE users_id = pg_temp.u(1);
INSERT INTO payment_details_table (payment_details_id, phone, fullname) VALUES ('00000000-0000-0000-0000-000000000071', '1', 'TEST ADA NGOZI'), ('00000000-0000-0000-0000-000000000072', '1', 'BOLA TEST'), ('00000000-0000-0000-0000-000000000073', '1', 'BOLA TEST');
INSERT INTO payment_profile_table (users_id, payment_method_id, payment_details_id, payment_profile_sell_active, payment_profile_receiver, sort_created_id)
SELECT pg_temp.u(1), CASE WHEN i = 3 THEN '00000000-0000-0000-0000-0000000000d8'::uuid ELSE '00000000-0000-0000-0000-0000000000d7'::uuid END, ('00000000-0000-0000-0000-00000000007' || i)::uuid, true, false, '9' || i FROM generate_series(1, 3) i;
UPDATE pools_table SET pools_completed_at = now()::text WHERE pools_id = '00000000-0000-0000-0000-0000000000b1';
INSERT INTO pools_members_table (pools_id, users_id, pools_members_rank) VALUES ('00000000-0000-0000-0000-0000000000b1', pg_temp.u(1), 1);
UPDATE questions_table SET questions_reviewed_by = jsonb_build_object('en', pg_temp.u(1), 'fr', pg_temp.u(1)) WHERE questions_identity ->> 'en' IN ('Question 1', 'Question 2');
SET LOCAL session_replication_role = origin;
DO $t$
DECLARE r jsonb; names jsonb;
BEGIN
  PERFORM pg_temp.as_user(1);
  SELECT jsonb_object_agg(p -> 'payment_details' ->> 'fullname', p -> 'own_name') INTO names FROM fetch_withdraw_profiles('en', '00000000-0000-0000-0000-0000000000d7', 10, NULL) p;
  ASSERT names = '{"TEST ADA NGOZI": true, "BOLA TEST": false}', 'own name on a bank account: ' || coalesce(names::text, 'none');
  ASSERT (SELECT bool_and((p ->> 'own_name')::boolean) FROM fetch_withdraw_profiles('en', '00000000-0000-0000-0000-0000000000d8', 10, NULL) p), 'the rule is for bank accounts only';
  INSERT INTO platform_config_table (config_key, config_value) VALUES ('withdraw_name_match', 'off') ON CONFLICT (config_key) DO UPDATE SET config_value = 'off';
  ASSERT (SELECT bool_and((p ->> 'own_name')::boolean) FROM fetch_withdraw_profiles('en', '00000000-0000-0000-0000-0000000000d7', 10, NULL) p), 'the rule is switched off';
  r := get_quiz_result('en', '00000000-0000-0000-0000-0000000000b1');
  ASSERT r ->> 'status' = 'Pool.success' AND r -> 'quiz' ->> 'topics_id' = '00000000-0000-0000-0000-0000000000f1', 'the topic of a past game: ' || r::text;
  ASSERT get_quiz_result('en', gen_random_uuid()) ->> 'status' = 'Pool.not_available', 'no such game';
  r := role_metrics(pg_temp.u(4));
  ASSERT (r ->> 'content_approved')::int = 13 AND (r ->> 'content_reviewed')::int = 10, 'what player 4 wrote (12 questions and the topic) and checked: ' || r::text;
  r := role_metrics(pg_temp.u(1));
  ASSERT (r ->> 'content_approved')::int = 0 AND (r ->> 'content_reviewed')::int = 2, 'a question checked in two languages counts once: ' || r::text;
  ASSERT (SELECT bool_and(prosecdef) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('get_category_exists', 'get_topic_exists', 'get_question_exists')), 'they read as the owner';
END $t$;
