-- _paid_01: the first real paid game, once (row 2 of XII.1). STARTER, 200 coins, at least six people, 8pm Lagos on the day below, found by
-- everybody on Home, Games and /tonight. No other day gets a game: the daily switch goes back off in the same step.
-- Change the day in the line marked DAY, and the same line of the rollback, before applying. It must be applied by 7:50pm that day.
BEGIN;
UPDATE public.challenge_table SET challenge_visible = true WHERE users_id IS NULL AND challenge_key = 'STARTER';
UPDATE public.platform_config_table SET config_value = 'STARTER' WHERE config_key = 'scheduled_game_challenge';
UPDATE public.platform_config_table SET config_value = '20:00' WHERE config_key = 'scheduled_game_time';
UPDATE public.platform_config_table SET config_value = 'on' WHERE config_key = 'scheduled_games';
DO $d$
DECLARE r jsonb;
BEGIN
  r := public.schedule_daily_game(DATE '2027-01-02');   -- DAY
  IF r ->> 'status' <> 'Games.ok' THEN RAISE EXCEPTION 'The game was not made: %', r; END IF;
END $d$;
UPDATE public.platform_config_table SET config_value = 'off' WHERE config_key = 'scheduled_games';
COMMIT;
