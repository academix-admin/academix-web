-- Before the start: the game is cancelled and every entry comes back at once. After it: the results stay, STARTER is hidden again.
BEGIN;
SELECT public.cancel_pool_quiz(p.pools_id) FROM public.pools_table p JOIN public.scheduled_game_pool_table s USING (pools_id)
 WHERE s.game_date = DATE '2027-01-02' AND p.pools_job = 'PoolJob.waiting';   -- DAY
DELETE FROM public.scheduled_game_table g WHERE g.game_date = DATE '2027-01-02' AND NOT EXISTS (SELECT 1 FROM public.pools_table p JOIN public.scheduled_game_pool_table s USING (pools_id) WHERE s.game_date = g.game_date AND p.pools_job <> 'PoolJob.cancelled');   -- DAY
UPDATE public.challenge_table SET challenge_visible = false WHERE users_id IS NULL AND challenge_key = 'STARTER';
UPDATE public.platform_config_table SET config_value = 'MINI' WHERE config_key = 'scheduled_game_challenge';
UPDATE public.platform_config_table SET config_value = 'off' WHERE config_key = 'scheduled_games';
COMMIT;
