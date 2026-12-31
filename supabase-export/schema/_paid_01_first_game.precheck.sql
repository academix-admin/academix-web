-- Reads only. Expect: starter 1, price 200, least 6, day_free true, topics at least 1, daily 'off', money_open true, payment_fix true, waiting 0.
SELECT (SELECT count(*) FROM challenge_table WHERE users_id IS NULL AND challenge_key = 'STARTER') AS starter,
       (SELECT challenge_price FROM challenge_table WHERE users_id IS NULL AND challenge_key = 'STARTER') AS price,
       (SELECT challenge_min_participants FROM challenge_table WHERE users_id IS NULL AND challenge_key = 'STARTER') AS least,
       NOT EXISTS (SELECT 1 FROM scheduled_game_table WHERE game_date = DATE '2027-01-02') AS day_free,   -- DAY
       (SELECT count(*) FROM topics_table t WHERE t.topics_visible AND t.visibility = 'public' AND t.approval_status ->> 'en' = 'Approval.approved'
          AND (SELECT count(*) FROM questions_table q WHERE q.topics_id = t.topics_id AND q.questions_visible AND q.questions_bank = 'paid') >= 30) AS topics,
       (SELECT config_value FROM platform_config_table WHERE config_key = 'scheduled_games') AS daily,
       (SELECT bool_and(features_active) FROM features_table WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up', 'Features.withdraw')) AS money_open,
       (SELECT position('_pay_07' IN pg_get_functiondef(oid)) > 0 FROM pg_proc WHERE proname = 'handle_user_payment') AS payment_fix,
       (SELECT count(*) FROM pools_table WHERE pools_status IN ('Pools.open', 'Pools.sealed', 'Pools.active')) AS waiting,
       (SELECT jsonb_agg(jsonb_build_object('money', payment_wallet_currency, 'coins_for_one', payment_wallet_buy_rate, 'least_in', payment_wallet_buy_min, 'least_out', payment_wallet_sell_min)) FROM payment_wallet_table WHERE payment_wallet_currency IN ('NGN')) AS amounts;
