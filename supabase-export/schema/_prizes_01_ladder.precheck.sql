-- One row. The first three say this was written from what is live; games_unpaid may be any number (they keep their promise);
-- then what every many-player game would show afterwards is worked out by the file itself.
SELECT md5(pg_get_functiondef('public.reward_pool_quiz'::regproc)) AS reward_now, md5(pg_get_functiondef('public.pay_pool_quiz'::regproc)) AS pay_now, md5(pg_get_functiondef('public.fetch_payout_data'::regproc)) AS payout_now,
  (SELECT count(*) FROM pools_table WHERE pools_status <> 'Pools.closed' OR (pools_rewarded_at IS NULL AND pools_ranked_at IS NOT NULL)) AS games_unpaid,
  (SELECT jsonb_agg(jsonb_build_object('game', challenge_identity ->> 'en', 'price', challenge_price, 'questions', challenge_question_count, 'least', challenge_min_participants, 'prizes', ARRAY[challenge_top_share, challenge_mid_share, challenge_bot_share]) ORDER BY challenge_rank) FROM challenge_table WHERE challenge_visible) AS games;
