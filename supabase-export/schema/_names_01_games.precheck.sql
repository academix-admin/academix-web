-- One row. known: the ten names this renames, all there once; finder: the nightly game is the one this was written for.
SELECT (SELECT count(*) = 10 AND count(DISTINCT challenge_identity->>'en') = 10 FROM public.challenge_table WHERE users_id IS NULL) AS ten_games,
  (SELECT array_agg((challenge_identity->>'en') || ' / ' || coalesce(challenge_identity->>'fr', '-') ORDER BY challenge_rank) FROM public.challenge_table WHERE users_id IS NULL) AS names,
  (SELECT count(*) = 0 FROM public.challenge_table WHERE users_id IS NULL AND challenge_identity->>'en' NOT IN ('A-3','A-5','A-8','STARTER','MINI','EXTENDED','STANDARD','ADVANCED','PRO','PREMIUM')) AS all_known,
  position($a$challenge_identity->>'en' = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI')$a$ IN pg_get_functiondef('public.schedule_daily_game(date)'::regprocedure)) > 0 AS finder,
  NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'challenge_table' AND column_name = 'challenge_key') AS column_free;
